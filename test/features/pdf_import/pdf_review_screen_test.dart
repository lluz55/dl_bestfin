import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/pdf_import_provider.dart';
import 'package:bestfin/features/pdf_import/presentation/screens/pdf_review_screen.dart';
import 'package:uuid/uuid.dart';

PdfParsedTransaction _ocrTransaction({
  int amountCents = 5000,
  String type = 'expense',
  String institution = 'Nubank',
  Set<ReceiptField> lowConfidence = const <ReceiptField>{},
  DateTime? date,
  String? receiptId,
  String? duplicateOf,
  DateTime? duplicateOfDate,
  bool selected = true,
}) {
  return PdfParsedTransaction(
    date: date ?? DateTime(2024, 3, 10),
    description: 'Pix recebido',
    amountCents: amountCents,
    type: type,
    accountName: '',
    institution: institution,
    origin: ImportOrigin.ocr,
    lowConfidence: lowConfidence,
    receiptId: receiptId,
    duplicateOf: duplicateOf,
    duplicateOfDate: duplicateOfDate,
    selected: selected,
  );
}

Future<void> _pumpReview(
  WidgetTester tester,
  AppDatabase db,
  List<PdfParsedTransaction> transactions,
) async {
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: PdfReviewScreen(transactions: transactions),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _insertAccount(AppDatabase db, String name) async {
  await db.accountsDao.insertAccount(
    AccountsCompanion.insert(
      id: const Uuid().v4(),
      name: name,
      type: 'checking',
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('campo de baixa confiança é destacado e some ao editar', (
    tester,
  ) async {
    await _insertAccount(db, 'Carteira');
    final transaction = _ocrTransaction(
      amountCents: 0,
      lowConfidence: const {
        ReceiptField.amount,
        ReceiptField.date,
        ReceiptField.type,
      },
    );

    await _pumpReview(tester, db, [transaction]);

    expect(find.text('Confira'), findsNWidgets(3));
    expect(find.text('Lido por OCR'), findsOneWidget);

    final checkbox = tester.widget<Checkbox>(
      find.byKey(const Key('parsed-tile-checkbox-0')),
    );
    expect(
      checkbox.onChanged,
      isNull,
      reason: 'valor ausente/zero não pode ser marcado',
    );

    // Edita o valor pelo mesmo teclado/máscara do formulário de transação.
    await tester.tap(find.byKey(const Key('parsed-tile-amount-0')));
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Confirmar Valor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar Valor'));
    await tester.pumpAndSettle();

    // Edita a data pelo seletor padrão do app.
    await tester.tap(find.byKey(const Key('parsed-tile-date-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Edita o tipo para receita.
    await tester.tap(find.text('Receita'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PdfReviewScreen)),
    );
    final updated = container.read(pdfImportProvider).value!.single;
    expect(updated.amountCents, 2500);
    expect(updated.date.day, 15);
    expect(updated.type, 'income');
    expect(updated.lowConfidence, isEmpty);
    expect(find.text('Confira'), findsNothing);
  });

  testWidgets('item já importado exibe aviso e vem desmarcado', (tester) async {
    final accountId = const Uuid().v4();
    await db.accountsDao.insertAccount(
      AccountsCompanion.insert(
        id: accountId,
        name: 'Carteira',
        type: 'checking',
      ),
    );
    await db.transactionsDao.createTransaction(
      data: TransactionsCompanion.insert(
        id: const Uuid().v4(),
        date: DateTime(2024, 2, 1),
        description: 'Pix existente',
        type: 'expense',
        notes: const Value('Comprovante: E123'),
      ),
      accountId: accountId,
      amount: 5000,
    );

    final transaction = _ocrTransaction(receiptId: 'E123');

    await _pumpReview(tester, db, [transaction]);

    expect(find.text('Já importado em 01/02/2024'), findsOneWidget);
    final checkbox = tester.widget<Checkbox>(
      find.byKey(const Key('parsed-tile-checkbox-0')),
    );
    expect(checkbox.value, isFalse);
  });

  testWidgets('item OCR sem conta compatível exige escolha e não cria conta', (
    tester,
  ) async {
    await _insertAccount(db, 'Carteira');
    final transaction = _ocrTransaction(institution: 'Nubank');

    await _pumpReview(tester, db, [transaction]);

    expect(find.text('Selecione uma conta'), findsOneWidget);
    expect(find.textContaining('Auto ('), findsNothing);

    final confirmBackground = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Importar 1 transações'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(confirmBackground.onPressed, isNull);

    await tester.tap(find.text('Importar 1 transações'));
    await tester.pumpAndSettle();

    final accounts = await db.select(db.accounts).get();
    expect(accounts, hasLength(1));
    expect(accounts.single.name, 'Carteira');
  });

  testWidgets('item OCR com conta compatível oferece Auto', (tester) async {
    await _insertAccount(db, 'NUBANK');
    final transaction = _ocrTransaction(institution: 'Nubank');

    await _pumpReview(tester, db, [transaction]);

    expect(find.text('Auto (NUBANK)'), findsOneWidget);
    final confirmBackground = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Importar 1 transações'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(confirmBackground.onPressed, isNotNull);
  });

  testWidgets('categoria vinda de regra aparece na revisão e é gravada', (
    tester,
  ) async {
    await _insertAccount(db, 'Carteira');
    await db.categoriesDao.insertCategory(
      CategoriesCompanion.insert(
        id: 'cat-pix',
        name: 'Transferências',
        icon: 'swap',
        color: '#000000',
        type: 'expense',
      ),
    );
    await db
        .into(db.categorizationRules)
        .insert(
          CategorizationRulesCompanion.insert(
            id: 'rule-pix',
            pattern: 'pix',
            categoryId: 'cat-pix',
          ),
        );

    await _pumpReview(tester, db, [_ocrTransaction()]);

    expect(find.byKey(const Key('parsed-tile-rule-0')), findsOneWidget);
    expect(find.text('Transferências · regra'), findsOneWidget);

    // Descrição que deixa de casar com a regra remove a sugestão.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PdfReviewScreen)),
    );
    container.read(pdfImportProvider.notifier).updateDescription(0, 'Mercado');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('parsed-tile-rule-0')), findsNothing);

    container.read(pdfImportProvider.notifier).updateDescription(0, 'Pix X');
    await tester.pumpAndSettle();
    expect(find.text('Transferências · regra'), findsOneWidget);
    expect(
      container.read(pdfImportProvider).value!.single.ruleCategoryId,
      'cat-pix',
    );
  });
}
