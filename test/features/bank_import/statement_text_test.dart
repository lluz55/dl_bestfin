import 'dart:convert';
import 'dart:typed_data';

import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/statement_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseStatementAmount', () {
    test('formato brasileiro com milhar', () {
      expect(parseStatementAmount('1.234,56', decimalSeparator: ','), 123456);
      expect(parseStatementAmount('R\$ 10,00', decimalSeparator: ','), 1000);
    });

    test('detecta o separador decimal quando não informado', () {
      expect(parseStatementAmount('-45.90'), -4590);
      expect(parseStatementAmount('45,90'), 4590);
      expect(parseStatementAmount('100'), 10000);
    });

    test('negativos: parênteses, sinal à direita e sufixo D', () {
      expect(parseStatementAmount('(12,50)', decimalSeparator: ','), -1250);
      expect(parseStatementAmount('12,00-', decimalSeparator: ','), -1200);
      expect(parseStatementAmount('123,45 D'), -12345);
      expect(parseStatementAmount('123,45 C'), 12345);
    });

    test('arredonda a partir da terceira casa', () {
      expect(parseStatementAmount('10.005'), 1001);
      expect(parseStatementAmount('10.004'), 1000);
    });

    test('texto não numérico devolve null', () {
      expect(parseStatementAmount('abc'), isNull);
      expect(parseStatementAmount(''), isNull);
      expect(parseStatementAmount('1,2,3', decimalSeparator: ','), isNull);
    });
  });

  group('buildStatementDate', () {
    test('rejeita dia/mês impossíveis', () {
      expect(buildStatementDate(2026, 2, 31), isNull);
      expect(buildStatementDate(2026, 13, 1), isNull);
      expect(buildStatementDate(2024, 2, 29), DateTime(2024, 2, 29));
    });
  });

  group('decodeStatementBytes', () {
    test('remove BOM de UTF-8', () {
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, 0x61, 0x62]);
      expect(decodeStatementBytes(bytes), 'ab');
    });

    test('rejeita arquivo vazio, binário e grande demais', () {
      expect(
        () => decodeStatementBytes(Uint8List(0)),
        throwsA(isA<BankImportException>()),
      );
      expect(
        () => decodeStatementBytes(Uint8List.fromList([0x61, 0x00, 0x62])),
        throwsA(isA<BankImportException>()),
      );
      final big = Uint8List(kBankImportMaxBytes + 1)
        ..fillRange(0, kBankImportMaxBytes + 1, 0x41);
      expect(
        () => decodeStatementBytes(big),
        throwsA(isA<BankImportException>()),
      );
    });

    test('UTF-8 válido é lido como UTF-8', () {
      final bytes = Uint8List.fromList(utf8.encode('Padaria São João'));
      expect(decodeStatementBytes(bytes), 'Padaria São João');
    });

    test('bytes não UTF-8 caem para Windows-1252', () {
      // "Café – €10 “x”" em Windows-1252.
      final bytes = Uint8List.fromList([
        0x43, 0x61, 0x66, 0xE9, 0x20, 0x96, 0x20, 0x80, 0x31, 0x30, //
        0x20, 0x93, 0x78, 0x94,
      ]);
      expect(decodeStatementBytes(bytes), 'Café – €10 “x”');
    });
  });

  group('decodeWindows1252', () {
    test('coincide com Latin-1 fora da faixa 0x80–0x9F', () {
      final bytes = [for (var b = 0x20; b < 0x80; b++) b, 0xA0, 0xC7, 0xFF];
      expect(decodeWindows1252(bytes), latin1.decode(bytes));
    });

    test('mapeia a faixa 0x80–0x9F e preserva bytes indefinidos', () {
      expect(decodeWindows1252([0x80, 0x85, 0x8A, 0x9F]), '€…ŠŸ');
      expect(decodeWindows1252([0x81, 0x8D]).codeUnits, [0x81, 0x8D]);
    });
  });
}
