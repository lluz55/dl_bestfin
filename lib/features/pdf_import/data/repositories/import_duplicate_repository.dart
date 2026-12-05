import 'package:bestfin/core/database/daos/transactions_dao.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/resolve_import_duplicates.dart';

/// Implementação de [DuplicateLookup] sobre o [TransactionsDao].
class DbImportDuplicateLookup implements DuplicateLookup {
  const DbImportDuplicateLookup(this._dao);

  final TransactionsDao _dao;

  @override
  Future<DuplicateMatch?> findByReceiptId(String receiptId) async {
    final transaction = await _dao.findTransactionByReceiptId(receiptId);
    if (transaction == null) return null;
    return DuplicateMatch(
      transactionId: transaction.id,
      date: transaction.date,
    );
  }

  @override
  Future<DuplicateMatch?> findPossibleDuplicate({
    required int amountCents,
    required String type,
    required DateTime date,
  }) async {
    final transaction = await _dao.findTransactionByAmountTypeAndDate(
      amountCents: amountCents,
      type: type,
      date: date,
    );
    if (transaction == null) return null;
    return DuplicateMatch(
      transactionId: transaction.id,
      date: transaction.date,
    );
  }
}
