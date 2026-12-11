import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/suggest_categories.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

final categorizationRuleRepositoryProvider =
    Provider<CategorizationRuleRepository>((ref) {
      final database = ref.watch(databaseProvider);
      final transactions = ref.watch(transactionRepositoryProvider);
      return CategorizationRuleRepositoryImpl(
        database,
        onTransactionsChanged: transactions.enqueueTransactionsSync,
      );
    });

/// Regras do usuário na ordem de avaliação (prioridade crescente).
final categorizationRulesProvider = StreamProvider<List<CategorizationRule>>((
  ref,
) {
  return ref.watch(categorizationRuleRepositoryProvider).watchRules();
});

/// Só as regras ativas — o que os pontos de sugestão de categoria consomem
/// (lançamento rápido, formulário, importações). Lista vazia enquanto carrega.
final activeCategorizationRulesProvider = Provider<List<CategorizationRule>>((
  ref,
) {
  final rules = ref.watch(categorizationRulesProvider).value ?? const [];
  return [
    for (final rule in rules)
      if (rule.isActive) rule,
  ];
});

/// Histórico de descrições já categorizadas (agregado), lido sob demanda pelo
/// formulário de transação e pela tela de regras.
final categorizedHistoryProvider =
    FutureProvider.autoDispose<List<CategorizedDescription>>((ref) {
      return ref
          .watch(transactionRepositoryProvider)
          .getCategorizedDescriptions();
    });

/// Regras sugeridas a partir de descrições recorrentes do histórico que
/// nenhuma regra existente cobre.
final ruleSuggestionsProvider =
    FutureProvider.autoDispose<List<RuleSuggestion>>((ref) async {
      final history = await ref.watch(categorizedHistoryProvider.future);
      final rules = ref.watch(categorizationRulesProvider).value ?? const [];
      final categories = ref.watch(allFlatCategoriesProvider);
      return suggestRules(
        history,
        rules,
        allowedCategoryIds: {
          for (final c in categories)
            if (!c.isArchived) c.id,
        },
      );
    });
