import 'package:bestfin/core/database/daos/transactions_dao.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/usecases/resolve_bank_import_duplicates.dart';

/// Implementação de [BankImportLookup] sobre o [TransactionsDao].
class DbBankImportLookup implements BankImportLookup {
  const DbBankImportLookup(this._dao);

  final TransactionsDao _dao;

  @override
  Future<List<ExistingTransactionRef>> findByExternalIds(
    List<String> externalIds,
  ) async {
    final rows = await _dao.findByExternalIds(externalIds);
    return [
      for (final tx in rows)
        ExistingTransactionRef(
          id: tx.id,
          date: tx.date,
          amountCents: tx.rawAmount ?? 0,
          type: tx.type,
          externalId: tx.externalId,
        ),
    ];
  }

  @override
  Future<List<ExistingTransactionRef>> findInDateRange(
    BankImportDestination destination, {
    required DateTime start,
    required DateTime end,
  }) async {
    // O caso de uso trabalha com dias em UTC; a consulta usa o dia local.
    final rows = await _dao.findTransactionsForDestination(
      accountId: destination.isCreditCard ? null : destination.accountId,
      creditCardId: destination.creditCardId,
      start: DateTime(start.year, start.month, start.day),
      end: DateTime(end.year, end.month, end.day),
    );
    return [
      for (final row in rows)
        ExistingTransactionRef(
          id: row.transaction.id,
          date: row.transaction.date,
          amountCents: row.amountCents,
          type: row.transaction.type,
          externalId: row.transaction.externalId,
        ),
    ];
  }
}
