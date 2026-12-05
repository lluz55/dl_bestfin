import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/recurring/data/preferences/recurring_suggestion_dismissals.dart';
import 'package:bestfin/features/recurring/domain/models/recurring_rule.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_provider.dart';
import 'package:bestfin/features/recurring/presentation/widgets/recurring_suggestions_banner.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/transaction_form_modal_overlay.dart';

const String _accountId = 'acc-1';
const String _categoryId = 'cat-streaming';
const String _suggestionKey = 'expense|desc:assinatura netflix|monthly';

/// Quatro ocorrências mensais regulares (dia 1) no valor fixo de R$ 49,90.
List<TransactionModel> _monthlyHistory() {
  final now = DateTime.now();
  return [
    for (var monthsAgo = 3; monthsAgo >= 0; monthsAgo--)
      _tx(
        id: 'tx-$monthsAgo',
        date: DateTime(now.year, now.month - monthsAgo, 1),
        amount: 4990,
      ),
  ];
}

TransactionModel _tx({
  required String id,
  required DateTime date,
  required int amount,
}) {
  return TransactionModel(
    id: id,
    date: date,
    description: 'Assinatura Netflix',
    type: TransactionType.expense,
    categoryId: _categoryId,
    isCompleted: true,
    isConfirmed: true,
    createdAt: date,
    updatedAt: date,
    entries: [
      EntryModel(
        id: '$id-entry',
        transactionId: id,
        accountId: _accountId,
        amount: amount,
        type: 'debit',
        createdAt: date,
      ),
    ],
  );
}

Future<void> _seedReferenceData(AppDatabase db) async {
  await db.accountsDao.insertAccount(
    AccountsCompanion.insert(
      id: _accountId,
      name: 'Carteira',
      type: 'checking',
    ),
  );
  await db.categoriesDao.insertCategory(
    CategoriesCompanion.insert(
      id: _categoryId,
      name: 'Streaming',
      icon: 'movie',
      color: '9C27B0',
      type: 'expense',
    ),
  );
}

List<Override> _overrides(AppDatabase db, List<TransactionModel> history) {
  return [
    databaseProvider.overrideWithValue(db),
    // Streams reais do Drift não emitem sob o relógio falso do testWidgets: o
    // formulário resolve o nome da categoria por este provider, então ele é
    // alimentado com valor fixo (como o histórico de transações abaixo).
    categoriesTreeProvider.overrideWith(
      (ref) => Stream.value([
        CategoryModel(
          id: _categoryId,
          name: 'Streaming',
          icon: 'movie',
          color: '9C27B0',
          type: 'expense',
          isSystem: false,
          isArchived: false,
          createdAt: DateTime(2026),
        ),
      ]),
    ),
    allTransactionsStreamProvider.overrideWith((ref) => Stream.value(history)),
    allRecurringProvider.overrideWith(
      (ref) => Stream.value(const <RecurringRuleModel>[]),
    ),
    activeRecurringProvider.overrideWith(
      (ref) => Stream.value(const <RecurringRuleModel>[]),
    ),
    pausedRecurringProvider.overrideWith(
      (ref) => Stream.value(const <RecurringRuleModel>[]),
    ),
    finishedRecurringProvider.overrideWith(
      (ref) => Stream.value(const <RecurringRuleModel>[]),
    ),
  ];
}

Future<void> _pumpBanner(
  WidgetTester tester,
  AppDatabase db,
  List<TransactionModel> history,
) async {
  await tester.binding.setSurfaceSize(const Size(420, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // Desmonta a árvore antes de fechar o banco: streams do Drift ativos
  // seguram o db.close() do tearDown.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(db, history),
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Stack(
            children: [
              RecurringSuggestionsBanner(),
              TransactionFormModalOverlay(),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // O formulário lê o nome da categoria no initState: mantém o provider
  // (alimentado por stream do banco) escutado e carregado antes de abri-lo.
  final container = ProviderScope.containerOf(
    tester.element(find.byType(RecurringSuggestionsBanner)),
  );
  final categories = container.listen(allFlatCategoriesProvider, (_, _) {});
  addTearDown(categories.close);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedReferenceData(db);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'transformar em regra abre o formulário preenchido e nada é criado antes',
    (tester) async {
      final history = _monthlyHistory();
      await _pumpBanner(tester, db, history);

      expect(
        find.text('Encontrei 1 lançamento que parece recorrente'),
        findsOneWidget,
      );

      await tester.tap(
        find.text('Encontrei 1 lançamento que parece recorrente'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sugestões de recorrência'), findsOneWidget);
      expect(find.text('Assinatura Netflix'), findsOneWidget);
      expect(find.text('Valor variável — sugerimos a mediana.'), findsNothing);

      await tester.tap(find.text('Transformar em regra'));
      await tester.pumpAndSettle();

      // Assistente de recorrência já em primeiro plano, com a frequência
      // sugerida selecionada.
      expect(find.text('Repetir Transação'), findsOneWidget);
      final monthlyChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Mensal'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(monthlyChip.selected, isTrue);

      // Formulário preenchido com a descrição e a categoria da sugestão.
      expect(find.text('Assinatura Netflix'), findsOneWidget);
      expect(find.text('Streaming'), findsOneWidget);

      // Nada foi criado antes da confirmação do usuário.
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await db.select(db.recurringRules).get(), isEmpty);

      // Descarta o ProviderScope aqui: o Drift agenda um Timer ao fechar os
      // streams e ele precisa disparar antes da verificação de invariantes.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('dispensar persiste e a sugestão não volta', (tester) async {
    final history = _monthlyHistory();
    await _pumpBanner(tester, db, history);

    await tester.tap(find.text('Encontrei 1 lançamento que parece recorrente'));
    await tester.pumpAndSettle();

    expect(find.text('Assinatura Netflix'), findsOneWidget);
    await tester.tap(find.text('Dispensar'));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma sugestão pendente.'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList(kDismissedRecurringSuggestionsKey),
      contains(_suggestionKey),
    );

    // Nova árvore/provider scope: a dispensa persistida filtra a sugestão.
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(db, history),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: RecurringSuggestionsBanner()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Encontrei'), findsNothing);

    // Descarta o ProviderScope aqui: o Drift agenda um Timer ao fechar os
    // streams e ele precisa disparar antes da verificação de invariantes.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
