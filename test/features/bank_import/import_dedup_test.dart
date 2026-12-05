import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/usecases/build_import_external_ids.dart';
import 'package:bestfin/features/bank_import/domain/usecases/resolve_bank_import_duplicates.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLookup implements BankImportLookup {
  _FakeLookup({this.byExternalId = const [], this.inRange = const []});

  final List<ExistingTransactionRef> byExternalId;
  final List<ExistingTransactionRef> inRange;
  DateTime? rangeStart;
  DateTime? rangeEnd;

  @override
  Future<List<ExistingTransactionRef>> findByExternalIds(
    List<String> externalIds,
  ) async {
    return [
      for (final ref in byExternalId)
        if (externalIds.contains(ref.externalId)) ref,
    ];
  }

  @override
  Future<List<ExistingTransactionRef>> findInDateRange(
    BankImportDestination destination, {
    required DateTime start,
    required DateTime end,
  }) async {
    rangeStart = start;
    rangeEnd = end;
    return inRange;
  }
}

BankStatementEntry entry({
  required int day,
  required int cents,
  String type = 'expense',
  String description = 'Mercado',
  String? fitId,
}) {
  return BankStatementEntry(
    date: DateTime(2026, 1, day),
    description: description,
    amountCents: cents,
    type: type,
    fitId: fitId,
  );
}

void main() {
  group('buildImportExternalIds', () {
    test('FITID único vira ofx:<destino>:<FITID>', () {
      final ids = buildImportExternalIds([
        entry(day: 5, cents: 1000, fitId: 'F1'),
        entry(day: 6, cents: 2000, fitId: 'F2'),
      ], destinationKey: 'acc-1');

      expect(ids, ['ofx:acc-1:F1', 'ofx:acc-1:F2']);
    });

    test('FITID repetido no arquivo cai para hash', () {
      final ids = buildImportExternalIds([
        entry(day: 5, cents: 1000, fitId: 'X'),
        entry(day: 6, cents: 2000, fitId: 'X'),
      ], destinationKey: 'acc-1');

      expect(ids.every((id) => id.startsWith('hash:')), isTrue);
      expect(ids[0], isNot(ids[1]));
    });

    test('lançamentos idênticos continuam distintos e estáveis', () {
      final entries = [entry(day: 5, cents: 500), entry(day: 5, cents: 500)];
      final first = buildImportExternalIds(entries, destinationKey: 'acc-1');
      final second = buildImportExternalIds(entries, destinationKey: 'acc-1');

      expect(first[0], isNot(first[1]));
      expect(first, second);
    });

    test('hash ignora caixa, acento e espaços extras da descrição', () {
      final a = buildImportExternalIds([
        entry(day: 5, cents: 500, description: 'Café  da Manhã'),
      ], destinationKey: 'acc-1');
      final b = buildImportExternalIds([
        entry(day: 5, cents: 500, description: 'cafe da manha'),
      ], destinationKey: 'acc-1');

      expect(a, b);
    });

    test('hash muda com destino, valor, tipo e data', () {
      final base = buildImportExternalIds([
        entry(day: 5, cents: 500),
      ], destinationKey: 'acc-1').single;

      expect(
        buildImportExternalIds([
          entry(day: 5, cents: 500),
        ], destinationKey: 'acc-2').single,
        isNot(base),
      );
      expect(
        buildImportExternalIds([
          entry(day: 5, cents: 501),
        ], destinationKey: 'acc-1').single,
        isNot(base),
      );
      expect(
        buildImportExternalIds([
          entry(day: 5, cents: 500, type: 'income'),
        ], destinationKey: 'acc-1').single,
        isNot(base),
      );
      expect(
        buildImportExternalIds([
          entry(day: 6, cents: 500),
        ], destinationKey: 'acc-1').single,
        isNot(base),
      );
    });
  });

  group('ResolveBankImportDuplicates', () {
    const account = BankImportDestination(accountId: 'acc-1');

    test('marca já importado, provável duplicata e linha nova', () async {
      final lookup = _FakeLookup(
        byExternalId: [
          ExistingTransactionRef(
            id: 'x',
            date: DateTime(2026, 1, 5),
            amountCents: 1000,
            type: 'expense',
            externalId: 'ofx:acc-1:F1',
          ),
        ],
        inRange: [
          ExistingTransactionRef(
            id: 'x',
            date: DateTime(2026, 1, 5),
            amountCents: 1000,
            type: 'expense',
            externalId: 'ofx:acc-1:F1',
          ),
          // Mesmo valor e tipo, 2 dias depois: provável duplicata.
          ExistingTransactionRef(
            id: 'y',
            date: DateTime(2026, 1, 8),
            amountCents: 2000,
            type: 'expense',
          ),
          // Mesmo valor, 4 dias depois: fora da janela.
          ExistingTransactionRef(
            id: 'z',
            date: DateTime(2026, 1, 14),
            amountCents: 3000,
            type: 'expense',
          ),
          // Mesmo valor e data, tipo diferente: não é duplicata.
          ExistingTransactionRef(
            id: 'w',
            date: DateTime(2026, 1, 10),
            amountCents: 4000,
            type: 'income',
          ),
        ],
      );

      final rows = await ResolveBankImportDuplicates(lookup).call([
        entry(day: 5, cents: 1000, fitId: 'F1'),
        entry(day: 6, cents: 2000, fitId: 'F2'),
        entry(day: 10, cents: 3000, fitId: 'F3'),
        entry(day: 10, cents: 4000, fitId: 'F4'),
      ], account);

      expect(rows[0].duplicateStatus, ImportDuplicateStatus.alreadyImported);
      expect(rows[0].selected, isFalse);
      expect(rows[0].externalId, 'ofx:acc-1:F1');

      expect(rows[1].duplicateStatus, ImportDuplicateStatus.probable);
      expect(rows[1].selected, isFalse);
      expect(rows[1].duplicateOfDate, DateTime(2026, 1, 8));

      expect(rows[2].duplicateStatus, ImportDuplicateStatus.none);
      expect(rows[2].selected, isTrue);

      expect(rows[3].duplicateStatus, ImportDuplicateStatus.none);
      expect(rows[3].selected, isTrue);
    });

    test('consulta a janela de ±2 dias em torno do extrato', () async {
      final lookup = _FakeLookup();
      await ResolveBankImportDuplicates(lookup).call([
        entry(day: 5, cents: 1000),
        entry(day: 10, cents: 2000),
      ], account);

      expect(lookup.rangeStart, DateTime.utc(2026, 1, 3));
      expect(lookup.rangeEnd, DateTime.utc(2026, 1, 13));
    });

    test('uma transação existente explica no máximo uma linha', () async {
      final lookup = _FakeLookup(
        inRange: [
          ExistingTransactionRef(
            id: 'y',
            date: DateTime(2026, 1, 6),
            amountCents: 2000,
            type: 'expense',
          ),
        ],
      );

      final rows = await ResolveBankImportDuplicates(lookup).call([
        entry(day: 6, cents: 2000, description: 'A'),
        entry(day: 6, cents: 2000, description: 'B'),
      ], account);

      expect(rows[0].duplicateStatus, ImportDuplicateStatus.probable);
      expect(rows[1].duplicateStatus, ImportDuplicateStatus.none);
      expect(rows[1].selected, isTrue);
    });

    test('crédito em cartão entra desmarcado e sinalizado', () async {
      const card = BankImportDestination(
        accountId: 'acc-1',
        creditCardId: 'card-1',
      );
      final rows = await ResolveBankImportDuplicates(_FakeLookup()).call([
        entry(day: 5, cents: 1000, fitId: 'F1'),
        entry(day: 6, cents: 5000, type: 'income', fitId: 'F2'),
      ], card);

      expect(rows[0].externalId, 'ofx:card:card-1:F1');
      expect(rows[0].selected, isTrue);
      expect(rows[0].needsAttention, isFalse);
      expect(rows[1].selected, isFalse);
      expect(rows[1].needsAttention, isTrue);
      expect(rows[1].isDuplicate, isFalse);
    });

    test('lista vazia não consulta nada', () async {
      final lookup = _FakeLookup();
      final rows = await ResolveBankImportDuplicates(lookup).call([], account);

      expect(rows, isEmpty);
      expect(lookup.rangeStart, isNull);
    });
  });
}
