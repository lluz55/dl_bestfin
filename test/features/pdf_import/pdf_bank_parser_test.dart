import 'package:bestfin/features/pdf_import/data/parsers/pdf_bank_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PdfBankParser.parseAmountCents', () {
    test('ponto de milhar sem vírgula', () {
      expect(PdfBankParser.parseAmountCents('1.500'), 150000);
      expect(PdfBankParser.parseAmountCents('12.000'), 1200000);
      expect(PdfBankParser.parseAmountCents('1.234.567'), 123456700);
    });

    test('milhar e decimal pt-BR', () {
      expect(PdfBankParser.parseAmountCents('1.234,56'), 123456);
    });

    test('ponto decimal quando não é padrão de milhar', () {
      expect(PdfBankParser.parseAmountCents('1234.56'), 123456);
      expect(PdfBankParser.parseAmountCents('50.00'), 5000);
    });

    test('vírgula decimal', () {
      expect(PdfBankParser.parseAmountCents('50,00'), 5000);
    });

    test('inteiro simples', () {
      expect(PdfBankParser.parseAmountCents('1500'), 150000);
    });

    test('valor inválido retorna null', () {
      expect(PdfBankParser.parseAmountCents('abc'), isNull);
      expect(PdfBankParser.parseAmountCents(''), isNull);
    });
  });
}
