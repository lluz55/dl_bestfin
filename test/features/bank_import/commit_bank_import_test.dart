import 'dart:convert';
import 'dart:typed_data';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/bank_import/data/repositories/bank_import_lookup_repository.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/csv_statement_parser.dart';
import 'package:bestfin/features/bank_import/domain/parsers/ofx_parser.dart';
import 'package:bestfin/features/bank_import/domain/usecases/commit_bank_import.dart';
import 'package:bestfin/features/bank_import/domain/usecases/resolve_bank_import_duplicates.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transactions_bulk.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Extrato de conta em OFX 1.x (SGML), no layout exportado por bancos
/// brasileiros (cabeçalho `CHARSET:1252`, FITID por lançamento, NAME/MEMO).
/// Dados fictícios.
const _ofxConta = '''
OFXHEADER:100
DATA:OFXSGML
VERSION:102
SECURITY:NONE
ENCODING:USASCII
CHARSET:1252
COMPRESSION:NONE
OLDFILEUID:NONE
NEWFILEUID:NONE

<OFX>
<SIGNONMSGSRSV1><SONRS><STATUS><CODE>0<SEVERITY>INFO</STATUS>
<DTSERVER>20260131120000[-03:EST]<LANGUAGE>POR</SONRS></SIGNONMSGSRSV1>
<BANKMSGSRSV1><STMTTRNRS><TRNUID>1001<STATUS><CODE>0<SEVERITY>INFO</STATUS>
<STMTRS><CURDEF>BRL
<BANKACCTFROM><BANKID>0341<ACCTID>12345-6<ACCTTYPE>CHECKING</BANKACCTFROM>
<BANKTRANLIST><DTSTART>20260101<DTEND>20260131
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260105<TRNAMT>-45.90<FITID>20260105001<MEMO>PADARIA SÃO JOÃO</STMTTRN>
<STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20260106<TRNAMT>1500.00<FITID>20260106001<MEMO>SALÁRIO EMPRESA</STMTTRN>
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260110<TRNAMT>-120.00<FITID>20260110001<MEMO>PIX ENVIADO – JOSÉ</STMTTRN>
</BANKTRANLIST>
<LEDGERBAL><BALAMT>1334.10<DTASOF>20260131</LEDGERBAL>
</STMTRS></STMTTRNRS></BANKMSGSRSV1>
</OFX>
''';

/// Extrato de conta em CSV no layout "Data,Valor,Identificador,Descrição"
/// usado por bancos digitais. Dados fictícios.
const _csvConta =
    'Data,Valor,Identificador,Descrição\n'
    '05/01/2026,-45.90,a1b2,Compra no débito - Padaria\n'
    '06/01/2026,1500.00,c3d4,Transferência recebida\n'
    '06/01/2026,1500.00,e5f6,Transferência recebida\n';

/// Bytes em Windows-1252, como os bancos costumam gerar o OFX SGML.
Uint8List _cp1252(String text) {
  const high = {'–': 0x96};
  return Uint8List.fromList([
    for (final rune in text.runes)
      high[String.fromCharCode(rune)] ?? (rune <= 0xFF ? rune : 0x3F),
  ]);
}

void main() {
  late AppDatabase db;
  late TransactionRepositoryImpl repository;
  late CommitBankImport commit;
  late ResolveBankImportDuplicates resolve;
  final now = DateTime(2026, 2, 1);
  const account = BankImportDestination(accountId: 'acc-1');

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TransactionRepositoryImpl(db);
    commit = CommitBankImport(CreateTransactionsBulk(repository));
    resolve = ResolveBankImportDuplicates(
      DbBankImportLookup(db.transactionsDao),
    );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'acc-1',
            name: 'Conta corrente',
            type: 'checking',
          ),
        );
  });

  tearDown(() async {
    repository.dispose();
    await db.close();
  });

  Future<List<BankImportRow>> review(
    BankStatementParseResult parsed,
    BankImportDestination destination,
  ) => resolve(parsed.entries, destination);

  group('OFX de conta', () {
    test('lê CP-1252, grava tudo e reimportação vem marcada', () async {
      final parsed = const OfxParser().parseBytes(_cp1252(_ofxConta), now: now);
      expect(parsed.skippedCount, 0);
      expect(parsed.entries.map((e) => e.description), [
        'PADARIA SÃO JOÃO',
        'SALÁRIO EMPRESA',
        'PIX ENVIADO – JOSÉ',
      ]);

      final rows = await review(parsed, account);
      expect(rows.every((r) => r.selected && !r.isDuplicate), isTrue);

      final count = await commit(
        rows: rows,
        destination: account,
        format: BankStatementFormat.ofx,
      );
      expect(count, 3);

      final txs = await db.select(db.transactions).get();
      expect(txs, hasLength(3));
      expect(txs.every((t) => t.source == 'ofx'), isTrue);
      expect(txs.map((t) => t.externalId).toSet(), {
        for (final r in rows) r.externalId,
      });

      // Entries guardam o valor positivo e o sentido em `type`: o saldo da
      // conta (débitos − créditos) reflete o extrato.
      final entries = await db.select(db.entries).get();
      final balance = entries
          .where((e) => e.accountId == 'acc-1')
          .fold<int>(
            0,
            (sum, e) => e.type == 'debit' ? sum + e.amount : sum - e.amount,
          );
      expect(balance, 150000 - 4590 - 12000);

      // Mesmo arquivo de novo: tudo "já importado", desmarcado, nada gravado.
      final again = await review(parsed, account);
      expect(
        again.every(
          (r) =>
              r.duplicateStatus == ImportDuplicateStatus.alreadyImported &&
              !r.selected,
        ),
        isTrue,
      );
      expect(
        await commit(
          rows: again,
          destination: account,
          format: BankStatementFormat.ofx,
        ),
        0,
      );
      expect(await db.select(db.transactions).get(), hasLength(3));
    });

    test('linha editada na revisão grava o valor editado e o id '
        'original', () async {
      final parsed = const OfxParser().parseBytes(_cp1252(_ofxConta), now: now);
      final rows = await review(parsed, account);
      final edited = [
        rows[0].copyWith(
          entry: rows[0].entry.copyWith(
            description: 'Padaria (café da manhã)',
            amountCents: 5000,
          ),
        ),
        for (final r in rows.skip(1)) r.copyWith(selected: false),
      ];

      await commit(
        rows: edited,
        destination: account,
        format: BankStatementFormat.ofx,
      );

      final tx = await db.select(db.transactions).getSingle();
      expect(tx.description, 'Padaria (café da manhã)');
      expect(tx.externalId, rows[0].externalId);

      // Reimportar reconhece a linha editada como já importada.
      final again = await review(parsed, account);
      expect(again[0].duplicateStatus, ImportDuplicateStatus.alreadyImported);
      expect(again[1].isDuplicate, isFalse);
    });
  });

  group('CSV de conta', () {
    test('linhas idênticas viram lançamentos distintos e a reimportação '
        'reconhece as duas', () async {
      const parser = CsvStatementParser();
      final table = parser.readTableFromBytes(
        Uint8List.fromList(utf8.encode(_csvConta)),
      );
      final parsed = parser.parse(table, parser.detectMapping(table), now: now);
      expect(parsed.entries, hasLength(3));

      final rows = await review(parsed, account);
      expect(rows.map((r) => r.externalId).toSet(), hasLength(3));

      await commit(
        rows: rows,
        destination: account,
        format: BankStatementFormat.csv,
      );
      final txs = await db.select(db.transactions).get();
      expect(txs, hasLength(3));
      expect(txs.every((t) => t.source == 'csv'), isTrue);

      final again = await review(parsed, account);
      expect(again.every((r) => r.isDuplicate && !r.selected), isTrue);
    });
  });

  group('destino cartão de crédito', () {
    setUp(() async {
      await db
          .into(db.creditCards)
          .insert(
            CreditCardsCompanion.insert(
              id: 'card-1',
              name: 'Cartão',
              limitAmount: 500000,
              closingDay: 5,
              dueDay: 12,
              accountId: 'acc-1',
            ),
          );
    });

    test('grava compras no cartão, sem entries, com o valor bruto', () async {
      const card = BankImportDestination(
        accountId: 'acc-1',
        creditCardId: 'card-1',
      );
      final rows = await resolve([
        BankStatementEntry(
          date: DateTime(2026, 1, 8),
          description: 'Streaming',
          amountCents: 3990,
          type: 'expense',
          fitId: 'C1',
        ),
      ], card);

      await commit(
        rows: rows,
        destination: card,
        format: BankStatementFormat.ofx,
      );

      final tx = await db.select(db.transactions).getSingle();
      expect(tx.creditCardId, 'card-1');
      expect(tx.rawAmount, 3990);
      expect(tx.externalId, 'ofx:card:card-1:C1');
      expect(await db.select(db.entries).get(), isEmpty);
    });
  });

  group('validateEditedStatementEntry', () {
    final base = BankStatementEntry(
      date: DateTime(2026, 1, 5),
      description: 'Mercado',
      amountCents: 1000,
      type: 'expense',
    );

    test('aceita edição válida', () {
      expect(validateEditedStatementEntry(base, now), isNull);
    });

    test('rejeita descrição vazia, valor zero e data fora da faixa', () {
      expect(
        validateEditedStatementEntry(base.copyWith(description: '  '), now),
        isNotNull,
      );
      expect(
        validateEditedStatementEntry(base.copyWith(amountCents: 0), now),
        isNotNull,
      );
      expect(
        validateEditedStatementEntry(
          base.copyWith(date: DateTime(1999, 12, 31)),
          now,
        ),
        isNotNull,
      );
      expect(
        validateEditedStatementEntry(
          base.copyWith(description: 'a\u0007b'),
          now,
        ),
        isNotNull,
      );
    });
  });
}
