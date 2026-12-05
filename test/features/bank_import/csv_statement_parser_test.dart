import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/csv_statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = CsvStatementParser();
  final now = DateTime(2026, 6, 30);

  group('layout com cabeçalho, ; e decimal com vírgula', () {
    const content =
        'Data;Descrição;Valor\n'
        '05/01/2026;Padaria São João;-45,90\n'
        '06/01/2026;Salário;1.500,00\n';

    test('detecta separador, colunas, data e decimal', () {
      final table = parser.readTable(content);
      final mapping = parser.detectMapping(table);

      expect(table.delimiter, ';');
      expect(mapping.hasHeader, isTrue);
      expect(mapping.dateColumn, 0);
      expect(mapping.descriptionColumn, 1);
      expect(mapping.amountColumn, 2);
      expect(mapping.usesSplitColumns, isFalse);
      expect(mapping.dateFormat, CsvDateFormat.dmy);
      expect(mapping.decimalSeparator, ',');
    });

    test('converte as linhas em lançamentos', () {
      final table = parser.readTable(content);
      final result = parser.parse(table, parser.detectMapping(table), now: now);

      expect(result.format, BankStatementFormat.csv);
      expect(result.skippedCount, 0);
      expect(result.entries, hasLength(2));
      expect(result.entries[0].date, DateTime(2026, 1, 5));
      expect(result.entries[0].description, 'Padaria São João');
      expect(result.entries[0].type, 'expense');
      expect(result.entries[0].amountCents, 4590);
      expect(result.entries[0].fitId, isNull);
      expect(result.entries[1].type, 'income');
      expect(result.entries[1].amountCents, 150000);
    });

    test('invertSign trata valores positivos como despesa', () {
      final table = parser.readTable(content);
      final mapping = parser.detectMapping(table).copyWith(invertSign: true);
      final result = parser.parse(table, mapping, now: now);

      expect(result.entries[0].type, 'income');
      expect(result.entries[1].type, 'expense');
    });
  });

  group('layout com débito/crédito, vírgula, data ISO e decimal com ponto', () {
    const content =
        'date,memo,debit,credit\n'
        '2026-01-05,Coffee,4.50,\n'
        '2026-01-06,Refund,,10.00\n'
        '2026-01-07,Nothing,,\n';

    test('detecta colunas separadas', () {
      final table = parser.readTable(content);
      final mapping = parser.detectMapping(table);

      expect(table.delimiter, ',');
      expect(mapping.hasHeader, isTrue);
      expect(mapping.amountColumn, isNull);
      expect(mapping.debitColumn, 2);
      expect(mapping.creditColumn, 3);
      expect(mapping.descriptionColumn, 1);
      expect(mapping.dateFormat, CsvDateFormat.ymd);
      expect(mapping.decimalSeparator, '.');
    });

    test('débito vira despesa, crédito vira receita e linha sem valor é '
        'ignorada', () {
      final table = parser.readTable(content);
      final result = parser.parse(table, parser.detectMapping(table), now: now);

      expect(result.entries, hasLength(2));
      expect(result.entries[0].type, 'expense');
      expect(result.entries[0].amountCents, 450);
      expect(result.entries[1].type, 'income');
      expect(result.entries[1].amountCents, 1000);
      expect(result.skippedCount, 1);
      expect(result.warnings.single, 'Linha 4: valor ausente');
    });
  });

  group('layout sem cabeçalho', () {
    test('campo entre aspas com separador e aspas escapadas', () {
      final table = parser.readTable(
        '05/01/2026;"Loja ""A""; filial";-10,00\n'
        '31/01/2026;Mercado;-20,00\n',
      );
      final mapping = parser.detectMapping(table);
      final result = parser.parse(table, mapping, now: now);

      expect(mapping.hasHeader, isFalse);
      expect(mapping.dateColumn, 0);
      expect(mapping.descriptionColumn, 1);
      expect(mapping.amountColumn, 2);
      expect(mapping.dateFormat, CsvDateFormat.dmy);
      expect(result.entries, hasLength(2));
      expect(result.entries[0].description, 'Loja "A"; filial');
      expect(result.entries[1].date, DateTime(2026, 1, 31));
    });

    test('detecta MM/dd/aaaa quando o segundo campo passa de 12', () {
      final table = parser.readTable(
        '01/31/2026,Store,-5.00\n'
        '02/15/2026,Shop,-6.00\n',
      );
      final mapping = parser.detectMapping(table);
      final result = parser.parse(table, mapping, now: now);

      expect(mapping.dateFormat, CsvDateFormat.mdy);
      expect(result.entries[0].date, DateTime(2026, 1, 31));
      expect(result.entries[1].date, DateTime(2026, 2, 15));
    });
  });

  group('validação', () {
    test('linhas com data ou valor inválidos são reportadas sem abortar', () {
      final table = parser.readTable(
        'Data;Descrição;Valor\n'
        '99/99/2026;Data ruim;-1,00\n'
        '05/01/2026;Valor ruim;abc\n'
        '05/01/1999;Antiga;-1,00\n'
        '05/01/2026;Boa;-2,00\n',
      );
      const mapping = CsvColumnMapping(
        hasHeader: true,
        dateColumn: 0,
        descriptionColumn: 1,
        amountColumn: 2,
      );
      final result = parser.parse(table, mapping, now: now);

      expect(result.entries.single.description, 'Boa');
      expect(result.skippedCount, 3);
      expect(result.warnings, [
        'Linha 2: data inválida',
        'Linha 3: valor inválido',
        'Linha 4: data fora da faixa aceita',
      ]);
    });

    test('mapeamento fora das colunas é rejeitado', () {
      final table = parser.readTable('05/01/2026;Mercado;-20,00\n');
      const mapping = CsvColumnMapping(
        hasHeader: false,
        dateColumn: 5,
        descriptionColumn: 1,
        amountColumn: 2,
      );

      expect(mapping.validate(table.columnCount), 'Escolha a coluna de data.');
      expect(
        () => parser.parse(table, mapping, now: now),
        throwsA(isA<BankImportException>()),
      );
    });

    test('arquivo vazio ou sem colunas é rejeitado', () {
      expect(() => parser.readTable(''), throwsA(isA<BankImportException>()));
      expect(
        () => parser.readTable('abc\ndef\n'),
        throwsA(isA<BankImportException>()),
      );
    });

    test('parseDate rejeita datas impossíveis', () {
      expect(
        CsvStatementParser.parseDate('31/02/2026', CsvDateFormat.dmy),
        isNull,
      );
      expect(
        CsvStatementParser.parseDate('05/01/26 10:30', CsvDateFormat.dmy),
        DateTime(2026, 1, 5),
      );
      expect(
        CsvStatementParser.parseDate('2026-01-05T10:30:00', CsvDateFormat.ymd),
        DateTime(2026, 1, 5),
      );
    });
  });
}
