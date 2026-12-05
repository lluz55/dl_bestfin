import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/budgets/domain/models/budget_model.dart';
import 'package:bestfin/features/budgets/presentation/providers/budgets_provider.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/insight_card.dart';
import 'package:bestfin/features/gamification/domain/models/financial_insight.dart';
import 'package:bestfin/features/gamification/presentation/providers/gamification_providers.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_suggestions_provider.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

const String _categoryId = 'cat-food';
const String _budgetId = 'budget-1';

/// A tela de teste só precisa de um destino identificável para cada rota.
Future<GoRouter> _pumpCard(
  WidgetTester tester, {
  required List<Override> overrides,
  ThemeData? theme,
  Size size = const Size(420, 1200),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) =>
            const Scaffold(body: SingleChildScrollView(child: InsightCard())),
      ),
      GoRoute(
        path: '/transactions',
        builder: (context, state) =>
            const Scaffold(body: Text('transactions-dest')),
      ),
      GoRoute(
        path: '/budgets',
        builder: (context, state) => const Scaffold(body: Text('budgets-dest')),
      ),
      GoRoute(
        path: '/recurring',
        builder: (context, state) =>
            const Scaffold(body: Text('recurring-dest')),
      ),
      GoRoute(
        path: '/gamification',
        builder: (context, state) =>
            const Scaffold(body: Text('gamification-dest')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Desmonta o card e os providers antes do fim do teste: o Drift agenda
/// timers ao fechar streams e os providers observados precisam ser descartados.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

List<Override> _overrides({
  required DashboardData dashboard,
  List<TransactionModel> transactions = const [],
  List<BudgetModel> budgets = const [],
  List<RecurringSuggestion> recurrences = const [],
  List<InsightModel> gamification = const [],
}) {
  return [
    // Streams reais do Drift não emitem sob o relógio falso do testWidgets:
    // todas as fontes do provider são alimentadas com valores fixos.
    dashboardProvider.overrideWith((ref) => Stream.value(dashboard)),
    allTransactionsStreamProvider.overrideWith(
      (ref) => Stream.value(transactions),
    ),
    currentPeriodBudgetsProvider.overrideWith((ref) => Stream.value(budgets)),
    recurringSuggestionsProvider.overrideWith(
      () => _FakeRecurringSuggestionsNotifier(recurrences),
    ),
    insightsFutureProvider.overrideWith((ref) async => gamification),
  ];
}

class _FakeRecurringSuggestionsNotifier extends RecurringSuggestionsNotifier {
  _FakeRecurringSuggestionsNotifier(this._suggestions);

  final List<RecurringSuggestion> _suggestions;

  @override
  Future<List<RecurringSuggestion>> build() async => _suggestions;
}

DashboardData _dashboardData({
  int income = 0,
  int expense = 0,
  List<CategoryRankingItem> ranking = const [],
}) {
  return DashboardData(
    totalBalance: 0,
    monthlyIncome: income,
    monthlyExpense: expense,
    categoryExpenses: const [],
    recentTransactions: const [],
    freeToSpendAmount: 0,
    freeToSpendPercentage: 0,
    upcomingTransactions: const [],
    activeGoals: const [],
    monthlyHistory: const [],
    netWorthHistory: const [],
    cashFlowHistory: const [],
    categoryRanking: ranking,
  );
}

CategoryModel _category() {
  return CategoryModel(
    id: _categoryId,
    name: 'Alimentação',
    icon: 'restaurant',
    color: '9C27B0',
    type: 'expense',
    isSystem: false,
    isArchived: false,
    createdAt: DateTime(2026),
  );
}

TransactionModel _expense({
  required String id,
  required DateTime date,
  required int amountInCents,
}) {
  return TransactionModel(
    id: id,
    date: date,
    description: 'Mercado',
    type: TransactionType.expense,
    categoryId: _categoryId,
    isCompleted: true,
    isConfirmed: true,
    createdAt: date,
    updatedAt: date,
    category: _category(),
    entries: [
      EntryModel(
        id: '$id-entry',
        transactionId: id,
        accountId: 'acc-1',
        amount: amountInCents,
        type: 'debit',
        createdAt: date,
      ),
    ],
  );
}

/// Seis meses de R$ 100,00 e o mês corrente em R$ 600,00: dispara a anomalia
/// de categoria (> 3 MADs, > R$ 50,00 e > 30%).
List<TransactionModel> _anomalyHistory() {
  final now = DateTime.now();
  return [
    for (var monthsAgo = 6; monthsAgo >= 1; monthsAgo--)
      _expense(
        id: 'history-$monthsAgo',
        date: DateTime(now.year, now.month - monthsAgo, 1),
        amountInCents: 10000,
      ),
    _expense(
      id: 'current',
      date: DateTime(now.year, now.month, 1),
      amountInCents: 60000,
    ),
  ];
}

BudgetModel _budget({int spentInCents = 85000}) {
  final now = DateTime.now();
  return BudgetModel(
    id: _budgetId,
    name: 'Mercado',
    categoryIds: const [],
    categories: const [],
    year: now.year,
    month: now.month,
    amount: 100000,
    rolloverAmount: 0,
    spent: spentInCents,
    createdAt: now,
  );
}

RecurringSuggestion _recurrence() {
  final now = DateTime.now();
  return RecurringSuggestion(
    key: 'expense|desc:netflix|monthly',
    description: 'Netflix',
    type: TransactionType.expense,
    periodicity: RecurringPeriodicity.monthly,
    suggestedAmountInCents: 4990,
    nextDate: now.add(const Duration(days: 5)),
    confidence: 0.9,
    isFixedAmount: true,
    occurrenceCount: 6,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    initialValuesHidden = false;
    CurrencyFormatter.valuesHidden = false;
  });

  testWidgets(
    'com insights mostra no máximo 3, na ordem de prioridade, e navega à categoria',
    (tester) async {
      await _pumpCard(
        tester,
        size: const Size(1280, 900),
        overrides: _overrides(
          dashboard: _dashboardData(
            income: 500000,
            expense: 360000,
            ranking: [
              CategoryRankingItem(
                category: _category(),
                amountInCents: 60000,
                percentage: 1.0,
              ),
            ],
          ),
          transactions: _anomalyHistory(),
          budgets: [_budget()],
          recurrences: [_recurrence()],
        ),
      );

      // Anomalia > orçamento > recorrência; o resumo fica de fora (limite 3).
      expect(find.text('FORA DO PADRÃO'), findsOneWidget);
      expect(find.text('ORÇAMENTO'), findsOneWidget);
      expect(find.text('RECORRÊNCIA'), findsOneWidget);
      expect(find.text('RESUMO'), findsNothing);

      final anomalyY = tester.getTopLeft(find.textContaining('Alimentação')).dy;
      final budgetY = tester.getTopLeft(find.textContaining('Mercado')).dy;
      final recurrenceY = tester.getTopLeft(find.textContaining('Netflix')).dy;
      expect(anomalyY, lessThan(budgetY));
      expect(budgetY, lessThan(recurrenceY));

      // Anomalia de categoria navega para a lista de transações filtrada.
      await tester.tap(find.textContaining('Alimentação'));
      await tester.pumpAndSettle();
      expect(find.text('transactions-dest'), findsOneWidget);

      await _unmount(tester);
    },
  );

  testWidgets('insight de orçamento navega para a lista de orçamentos', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      overrides: _overrides(dashboard: _dashboardData(), budgets: [_budget()]),
    );

    expect(find.text('ORÇAMENTO'), findsOneWidget);

    await tester.tap(find.textContaining('Mercado'));
    await tester.pumpAndSettle();
    expect(find.text('budgets-dest'), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('insight de recorrência navega para a lista de recorrências', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      overrides: _overrides(
        dashboard: _dashboardData(),
        recurrences: [_recurrence()],
      ),
    );

    expect(find.text('RECORRÊNCIA'), findsOneWidget);

    await tester.tap(find.textContaining('Netflix'));
    await tester.pumpAndSettle();
    expect(find.text('recurring-dest'), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('sem insights mantém as dicas de gamificação (tema escuro)', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      theme: AppTheme.dark,
      overrides: _overrides(
        dashboard: _dashboardData(),
        gamification: const [
          InsightModel(
            text: 'Você está indo bem!',
            icon: '💡',
            category: InsightCategory.savings,
          ),
        ],
      ),
    );

    expect(find.text('Você está indo bem!'), findsOneWidget);
    expect(find.text('Dica'), findsOneWidget);
    expect(find.text('INSIGHTS'), findsNothing);

    // O comportamento antigo continua: tocar leva ao hub de gamificação.
    await tester.tap(find.text('Você está indo bem!'));
    await tester.pumpAndSettle();
    expect(find.text('gamification-dest'), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('modo privacidade oculta os valores monetários', (tester) async {
    initialValuesHidden = true;

    await _pumpCard(
      tester,
      overrides: _overrides(
        dashboard: _dashboardData(income: 100000, expense: 50000),
      ),
    );

    expect(find.text('RESUMO'), findsOneWidget);
    expect(find.textContaining('•••••'), findsWidgets);
    expect(find.textContaining('1.000,00'), findsNothing);
    expect(find.textContaining('500,00'), findsNothing);

    await _unmount(tester);
  });
}
