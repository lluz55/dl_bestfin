import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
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

/// Transações existentes que casariam com [rule] — base do "testar regra" e
/// do "aplicar às existentes". Ignora transferências, divididas (a categoria
/// fica nos splits) e as que já estão na categoria da regra quando
/// [onlyChanging] é `true`.
List<TransactionModel> transactionsMatchingRule(
  CategorizationRule rule,
  List<TransactionModel> transactions, {
  bool onlyChanging = false,
}) {
  // O teste ignora o estado ativo/inativo: o usuário quer ver o efeito da
  // regra mesmo antes de ativá-la.
  final probe = rule.copyWith(isActive: true);
  return [
    for (final tx in transactions)
      if (!tx.isSplit &&
          tx.type.name != 'transfer' &&
          (!onlyChanging || tx.categoryId != rule.categoryId) &&
          ruleMatches(
            probe,
            description: tx.description,
            entityName: tx.entity?.name,
            type: tx.type.name,
          ))
        tx,
  ];
}
