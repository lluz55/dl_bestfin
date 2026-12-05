import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/pdf_import/data/repositories/import_duplicate_repository.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/resolve_import_duplicates.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/pdf_import_provider.dart';
import 'package:uuid/uuid.dart';

PdfParsedTransaction _parsed({
  DateTime? date,
  String description = 'Pix enviado',
  int amountCents = 5000,
  String type = 'expense',
  String? receiptId,
}) {
  return PdfParsedTransaction(
    date: date ?? DateTime(2024, 3, 10),
    description: description,
    amountCents: amountCents,
    type: type,
    accountName: '',
    institution: 'Nubank',
    receiptId: receiptId,
  );
}

void main() {
  late AppDatabase db;
  late String accountId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    accountId = const Uuid().v4();
    await db.accountsDao.insertAccount(
      AccountsCompanion.insert(id: accountId, name: 'Conta', type: 'checking'),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<Transaction> insertExisting({
    DateTime? date,
    String description = 'Existente',
    int amountCents = 5000,
    String type = 'expense',
    String? notes,
  }) async {
    await db.transactionsDao.createTransaction(
      data: TransactionsCompanion.insert(
        id: const Uuid().v4(),
        date: date ?? DateTime(2024, 3, 10),
        description: description,
        type: type,
        notes: Value(notes),
      ),
      accountId: accountId,
      amount: amountCents,
    );
    return (db.select(
      db.transactions,
    )..where((t) => t.description.equals(description))).getSingle();
  }

  Future<List<PdfParsedTransaction>> resolve(
    List<PdfParsedTransaction> transactions,
  ) {
    final useCase = ResolveImportDuplicates(
      DbImportDuplicateLookup(db.transactionsDao),
    );
    return useCase(transactions);
  }

  test(
    'mesmo receiptId no banco desmarca o item e preenche duplicateOf',
    () async {
      final existing = await insertExisting(notes: 'Comprovante: E123456789');

      final result = await resolve([_parsed(receiptId: 'E123456789')]);

      expect(result, hasLength(1));
      expect(result.single.duplicateOf, existing.id);
      expect(result.single.selected, isFalse);
      expect(result.single.possibleDuplicateOf, isNull);
    },
  );

  test('gravação escreve Comprovante: <id> em notes e null sem id', () async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(pdfImportProvider.notifier);
    notifier.setTransactions([
      _parsed(receiptId: 'EABC123'),
      _parsed(description: 'Sem identificador'),
    ]);

    final count = await notifier.commitImport(accountId);
    expect(count, 2);

    final rows = await db.select(db.transactions).get();
    final withReceipt = rows.singleWhere((t) => t.description == 'Pix enviado');
    final withoutReceipt = rows.singleWhere(
      (t) => t.description == 'Sem identificador',
    );
    expect(withReceipt.notes, 'Comprovante: EABC123');
    expect(withoutReceipt.notes, isNull);
  });

  test(
    'sem receiptId: avisa possível duplicata e mantém selecionado',
    () async {
      final existing = await insertExisting(
        date: DateTime(2024, 3, 10, 9),
        amountCents: 5000,
        type: 'expense',
      );

      final result = await resolve([
        _parsed(date: DateTime(2024, 3, 10, 18), amountCents: 5000),
      ]);

      expect(result.single.possibleDuplicateOf, existing.id);
      expect(result.single.duplicateOf, isNull);
      expect(result.single.selected, isTrue);
    },
  );

  test('sem receiptId: tipo ou data diferentes não geram aviso', () async {
    await insertExisting(
      date: DateTime(2024, 3, 10),
      amountCents: 5000,
      type: 'expense',
    );

    final result = await resolve([
      _parsed(date: DateTime(2024, 3, 10), amountCents: 5000, type: 'income'),
      _parsed(date: DateTime(2024, 3, 11), amountCents: 5000),
      _parsed(date: DateTime(2024, 3, 10), amountCents: 7000),
    ]);

    expect(result.every((t) => t.possibleDuplicateOf == null), isTrue);
  });

  test('dois itens com o mesmo receiptId: mantém só o primeiro', () async {
    final result = await resolve([
      _parsed(receiptId: 'E999', description: 'Primeiro'),
      _parsed(receiptId: 'E999', description: 'Segundo'),
    ]);

    expect(result, hasLength(1));
    expect(result.single.description, 'Primeiro');
  });
}
