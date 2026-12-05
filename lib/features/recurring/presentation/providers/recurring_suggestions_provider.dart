import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bestfin/features/recurring/data/preferences/recurring_suggestion_dismissals.dart';
import 'package:bestfin/features/recurring/domain/models/recurring_rule.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_provider.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Acima deste número de lançamentos a descoberta roda fora da thread de UI,
/// em isolate (`compute`/`Isolate.run`) — ver §9 da tarefa 83.
const int kRecurringDiscoveryIsolateThreshold = 5000;

/// Dispensas persistidas em [SharedPreferences].
///
/// Provider separado para que os testes possam trocar a implementação sem
/// tocar no disco (`SharedPreferences.setMockInitialValues`).
final recurringSuggestionDismissalsProvider =
    FutureProvider<RecurringSuggestionDismissals>((ref) async {
      final prefs = await SharedPreferences.getInstance();
      return RecurringSuggestionDismissals(prefs);
    });

/// Sugestões de recorrência descobertas no histórico, sem as já dispensadas.
///
/// Roda **sob demanda** (primeira leitura da tela de recorrências) e fica em
/// cache até o histórico mudar: os streams observados no [build] remontam o
/// estado a cada transação ou regra criada, editada ou excluída. Acima de
/// [kRecurringDiscoveryIsolateThreshold] lançamentos o cálculo é feito em
/// isolate.
final recurringSuggestionsProvider =
    AsyncNotifierProvider<
      RecurringSuggestionsNotifier,
      List<RecurringSuggestion>
    >(RecurringSuggestionsNotifier.new);

class RecurringSuggestionsNotifier
    extends AsyncNotifier<List<RecurringSuggestion>> {
  @override
  Future<List<RecurringSuggestion>> build() async {
    final transactions = await ref.watch(allTransactionsStreamProvider.future);
    final rules = await ref.watch(allRecurringProvider.future);
    final dismissals = await ref.watch(
      recurringSuggestionDismissalsProvider.future,
    );

    final now = DateTime.now();
    final discovered = transactions.length > kRecurringDiscoveryIsolateThreshold
        ? await compute(
            _discoverRecurringInIsolate,
            _RecurringDiscoveryArgs(
              transactions: transactions,
              rules: rules,
              now: now,
            ),
          )
        : discoverRecurring(transactions, rules, now);

    return [
      for (final suggestion in discovered)
        if (!dismissals.isDismissed(suggestion.key)) suggestion,
    ];
  }

  /// Dispensa [suggestion] de forma definitiva (persistida) e a remove da
  /// lista sem esperar um novo cálculo.
  Future<void> dismiss(RecurringSuggestion suggestion) async {
    final dismissals = await ref.read(
      recurringSuggestionDismissalsProvider.future,
    );
    await dismissals.dismiss(suggestion.key);

    final current = state.value;
    if (current == null) return;
    state = AsyncData([
      for (final item in current)
        if (item.key != suggestion.key) item,
    ]);
  }
}

/// Mensagem enviada ao isolate de descoberta (só dados simples).
class _RecurringDiscoveryArgs {
  const _RecurringDiscoveryArgs({
    required this.transactions,
    required this.rules,
    required this.now,
  });

  final List<TransactionModel> transactions;
  final List<RecurringRuleModel> rules;
  final DateTime now;
}

/// Descoberta pura executada em isolate — precisa ser função de topo para
/// [compute].
List<RecurringSuggestion> _discoverRecurringInIsolate(
  _RecurringDiscoveryArgs args,
) {
  return discoverRecurring(args.transactions, args.rules, args.now);
}
