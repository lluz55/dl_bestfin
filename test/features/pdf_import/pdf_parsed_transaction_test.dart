import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

PdfParsedTransaction _transaction() {
  return PdfParsedTransaction(
    date: DateTime(2024, 3, 10),
    description: 'Pix enviado',
    amountCents: 5000,
    type: 'expense',
    accountName: 'Conta',
    institution: 'Nubank',
  );
}

void main() {
  group('PdfParsedTransaction', () {
    test('defaults preservam o comportamento dos parsers de PDF', () {
      final transaction = _transaction();
      expect(transaction.origin, ImportOrigin.pdfText);
      expect(transaction.counterparty, isNull);
      expect(transaction.receiptId, isNull);
      expect(transaction.lowConfidence, isEmpty);
      expect(transaction.duplicateOf, isNull);
      expect(transaction.selected, isTrue);
    });

    test('copyWith cobre valor, data, tipo e campos novos', () {
      final updated = _transaction().copyWith(
        date: DateTime(2024, 4, 11),
        amountCents: 12345,
        type: 'income',
        origin: ImportOrigin.ocr,
        counterparty: 'Maria',
        receiptId: 'E123',
        lowConfidence: const {ReceiptField.amount, ReceiptField.date},
        duplicateOf: 'tx_1',
        selected: false,
      );

      expect(updated.date, DateTime(2024, 4, 11));
      expect(updated.amountCents, 12345);
      expect(updated.type, 'income');
      expect(updated.origin, ImportOrigin.ocr);
      expect(updated.counterparty, 'Maria');
      expect(updated.receiptId, 'E123');
      expect(updated.lowConfidence, {ReceiptField.amount, ReceiptField.date});
      expect(updated.duplicateOf, 'tx_1');
      expect(updated.selected, isFalse);
      expect(updated.description, 'Pix enviado');
      expect(updated.accountName, 'Conta');
      expect(updated.institution, 'Nubank');
    });
  });
}
