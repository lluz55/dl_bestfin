import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/transactions/domain/models/bulk_transaction_item.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transactions_bulk.dart';

/// Grava as linhas selecionadas da revisão usando o caso de uso de inserção
/// em massa existente — tudo-ou-nada, com a partida dobrada montada pelo
/// repositório de transações (entries para conta; `rawAmount` para cartão).
class CommitBankImport {
  const CommitBankImport(this._createBulk);

  final CreateTransactionsBulk _createBulk;

  /// Retorna a quantidade de transações gravadas (0 se nada selecionado).
  Future<int> call({
    required List<BankImportRow> rows,
    required BankImportDestination destination,
    required BankStatementFormat format,
  }) async {
    final selected = [
      for (final row in rows)
        if (row.selected) row,
    ];
    if (selected.isEmpty) return 0;

    final items = [
      for (final row in selected)
        BulkTransactionItem(
          date: row.entry.date,
          description: row.entry.description,
          type: row.entry.type,
          amount: row.entry.amountCents,
          categoryId: row.categoryId,
          entityId: row.entityId,
          accountId: destination.accountId,
          creditCardId: destination.creditCardId,
          externalId: row.externalId,
          source: format.id,
        ),
    ];
    await _createBulk(items);
    return items.length;
  }
}
