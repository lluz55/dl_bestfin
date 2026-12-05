import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/features/budgets/presentation/providers/budgets_provider.dart';
import 'package:bestfin/features/dashboard/domain/detect_spending_anomalies.dart';
import 'package:bestfin/features/dashboard/domain/insight_nlg_service.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_suggestions_provider.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Acima deste número de lançamentos a detecção de anomalias roda fora da
/// thread de UI, em isolate (`compute`) — ver §9 da tarefa 83.
const int dashboardInsightIsolateThreshold = 5000;

/// Quantas categorias do ranking do período entram no resumo.
const int dashboardInsightTopCategories = 3;

/// Insights do card do dashboard, prontos para exibição.
///
/// Roda **sob demanda** (primeira leitura do card) e fica em cache até o
/// histórico mudar: o notifier observa os streams já usados pelo dashboard,
/// pelos orçamentos e pelas recorrências, então só recalcula quando uma
/// transação, regra ou orçamento muda — nunca a cada rebuild do widget.
///
/// Tudo o que é exibido vem de primitivos já calculados pelos providers
/// existentes: o serviço de NLG ([InsightNlgService]) só transforma números em
/// frases. Nenhuma consulta extra ao banco é feita aqui.
final dashboardInsightsProvider =
    AsyncNotifierProvider<DashboardInsightsNotifier, List<DashboardInsight>>(
      DashboardInsightsNotifier.new,
    );

class DashboardInsightsNotifier extends AsyncNotifier<List<DashboardInsight>> {
  @override
  Future<List<DashboardInsight>> build() async {
    final now = DateTime.now();
    final privacyMode = ref.watch(valuesHiddenProvider);

    final dashboard = await ref.watch(dashboardProvider.future);
    final transactions = await ref.watch(allTransactionsStreamProvider.future);
    final budgets = await ref.watch(currentPeriodBudgetsProvider.future);
    final recurrences = await ref.watch(recurringSuggestionsProvider.future);

    final anomalies = transactions.length > dashboardInsightIsolateThreshold
        ? await compute(
            _detectSpendingAnomaliesInIsolate,
            _SpendingAnomalyArgs(transactions: transactions, now: now),
          )
        : detectSpendingAnomalies(transactions, now);

    final ranking = [...dashboard.categoryRanking]
      ..sort((a, b) {
        final byAmount = b.amountInCents.compareTo(a.amountInCents);
        if (byAmount != 0) return byAmount;
        return (a.category?.id ?? '').compareTo(b.category?.id ?? '');
      });

    return const InsightNlgService().generate(
      InsightNlgInput(
        now: now,
        privacyMode: privacyMode,
        summary: InsightPeriodSummary(
          incomeInCents: dashboard.monthlyIncome,
          expenseInCents: dashboard.monthlyExpense,
          balanceInCents: dashboard.monthlyIncome - dashboard.monthlyExpense,
        ),
        topCategories: [
          for (final item in ranking.take(dashboardInsightTopCategories))
            InsightTopCategory(
              categoryId: item.category?.id ?? '',
              categoryName: item.category?.displayName ?? 'Sem categoria',
              amountInCents: item.amountInCents,
            ),
        ],
        anomalies: anomalies,
        pendingRecurrences: recurrences,
        budgets: [
          for (final budget in budgets)
            InsightBudgetStatus(
              budgetId: budget.id,
              name: budget.displayName,
              spentInCents: budget.spent,
              limitInCents: budget.totalBudget,
            ),
        ],
      ),
    );
  }
}

/// Mensagem enviada ao isolate de anomalias (só dados simples).
class _SpendingAnomalyArgs {
  const _SpendingAnomalyArgs({required this.transactions, required this.now});

  final List<TransactionModel> transactions;
  final DateTime now;
}

/// Detecção pura executada em isolate — precisa ser função de topo para
/// [compute].
List<SpendingAnomaly> _detectSpendingAnomaliesInIsolate(
  _SpendingAnomalyArgs args,
) {
  return detectSpendingAnomalies(args.transactions, args.now);
}
