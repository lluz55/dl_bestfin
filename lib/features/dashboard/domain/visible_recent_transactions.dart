import 'package:bestfin/features/transactions/domain/models/transaction.dart';

/// Transações recentes sem as que têm exclusão pendente ("Desfazer") — elas
/// somem da lista na hora, antes da exclusão definitiva.
List<TransactionModel> visibleRecentTransactions(
  List<TransactionModel> transactions,
  Set<String> pendingDeletion,
) {
  if (pendingDeletion.isEmpty) return transactions;
  return [
    for (final tx in transactions)
      if (!pendingDeletion.contains(tx.id)) tx,
  ];
}
