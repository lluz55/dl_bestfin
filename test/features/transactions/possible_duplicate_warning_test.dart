import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/providers/default_account_provider.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/core/widgets/entity_autocomplete.dart';
import 'package:bestfin/features/accounts/domain/models/account.dart'
    as account_model;
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/credit_cards/domain/models/credit_card.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_cards_provider.dart';
import 'package:bestfin/features/goals/domain/models/goal.dart';
import 'package:bestfin/features/goals/presentation/providers/goals_provider.dart';
import 'package:bestfin/features/gamification/domain/services/gamification_service.dart';
import 'package:bestfin/features/gamification/presentation/providers/gamification_providers.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/possible_duplicates_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/screens/transaction_form_screen.dart';

const String _accountId = 'acc-1';
const String _categoryId = 'cat-market';
const String _entityId = 'ent-market';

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
      name: 'Mercado',
      icon: 'shopping_cart',
      color: 'orange',
      type: 'expense',
    ),
  );
  await db.entitiesDao.insertEntity(
    EntitiesCompanion.insert(id: _entityId, name: 'Mercado X', type: 'payee'),
  );
}

TransactionDraft _draft() {
  return const TransactionDraft(
    type: TransactionType.expense,
    amountInCents: 5000,
    description: 'MERCADO X LTDA',
    accountId: _accountId,
    categoryId: _categoryId,
    entityId: _entityId,
  );
}

/// Lançamento existente com a mesma conta, tipo, valor e descrição parecida.
TransactionModel _existingTransaction() {
  return duplicateCandidate(
    id: 'existing',
    date: DateTime.now(),
    description: 'Mercado X',
    type: TransactionType.expense,
    amountInCents: 5000,
    accountId: _accountId,
    entityId: _entityId,
    categoryId: _categoryId,
  );
}

/// Gamificação é um efeito colateral best-effort do salvamento: os checks de
/// badge abrem streams do Drift com `.first` e dependem do relógio real, então
/// não completam sob o tempo fake do teste — o `_save` fica pendurado e o
/// `db.close()` do teardown nunca retorna. O fluxo testado aqui (aviso de
/// duplicata + persistência) não depende da gamificação.
class _NoopGamificationService implements GamificationService {
  const _NoopGamificationService();

  @override
  Stream<String> get onBadgeUnlocked => const Stream.empty();

  @override
  Future<void> onTransactionCreated() async {}

  @override
  Future<void> onGoalUpdated() async {}

  @override
  Future<void> onFinancingUpdated() async {}

  @override
  Future<void> onInvestmentUpdated() async {}

  @override
  Future<void> onAppStarted() async {}
}

Future<void> _pumpForm(
  WidgetTester tester,
  AppDatabase db,
  List<TransactionModel> history,
) async {
  await tester.binding.setSurfaceSize(const Size(420, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  // Providers do banco resolvidos de forma síncrona (Stream.value): o
  // formulário lê categorias/favorecidos/contas no initState, então sem isso
  // ele nasce sem dados. Evita também os streams do Drift, que agendam um
  // timer de fechamento quando a árvore é desmontada (mesmo padrão do
  // entity_creation_offer_test).
  final accounts = (await db.select(db.accounts).get())
      .map((row) => account_model.Account.fromDb(row, 0))
      .toList();
  final categories = (await db.select(db.categories).get())
      .map(CategoryModel.fromDb)
      .toList();
  final entities = await db.select(db.entities).get();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        accountsProvider.overrideWith((ref) => Stream.value(accounts)),
        categoriesTreeProvider.overrideWith((ref) => Stream.value(categories)),
        allEntitiesProvider.overrideWith((ref) => Stream.value(entities)),
        creditCardsStreamProvider.overrideWith(
          (ref) => Stream.value(const <CreditCardModel>[]),
        ),
        activeGoalsProvider.overrideWith(
          (ref) => Stream.value(const <GoalModel>[]),
        ),
        allTransactionsStreamProvider.overrideWith(
          (ref) => Stream.value(history),
        ),
        gamificationServiceProvider.overrideWithValue(
          const _NoopGamificationService(),
        ),
        // A consulta é lida apenas no toque em "Salvar"; sem aquecer o
        // histórico o provider nasce vazio e o aviso nunca apareceria no
        // teste (no app a lista já está carregada pela tela anterior).
        // Injetamos o lookup já montado com o histórico para determinismo.
        possibleDuplicatesLookupProvider.overrideWithValue(
          PossibleDuplicatesLookup(history),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: TransactionFormScreen(draft: _draft(), onClose: () {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Desmonta a árvore dentro do teste: com o [ProviderScope] ativo, o
/// `db.close()` do tearDown espera streams/queries que a árvore ainda segura.
/// O `pump` com duração garante que os timers de fechamento do Drift rodem
/// antes do fim do teste.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    initialDefaultAccountId = _accountId;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedReferenceData(db);
  });

  tearDown(() async {
    initialDefaultAccountId = null;
    await db.close();
  });

  testWidgets('aviso de duplicata aparece e "salvar mesmo assim" salva', (
    tester,
  ) async {
    await _pumpForm(tester, db, [_existingTransaction()]);

    await tester.tap(find.text('Salvar'));
    await _advance(tester);

    expect(find.text('Possível duplicata'), findsOneWidget);
    expect(find.textContaining('Parece igual a'), findsOneWidget);

    // Aviso não bloqueante: nada foi gravado ainda.
    expect(await db.select(db.transactions).get(), isEmpty);

    await tester.tap(find.text('Salvar mesmo assim'));
    await _advance(tester);

    final saved = await db.select(db.transactions).get();
    expect(saved, hasLength(1));
    expect(saved.single.description, 'MERCADO X LTDA');
    expect(find.text('Possível duplicata'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('sem duplicata o aviso não aparece e salva direto', (
    tester,
  ) async {
    await _pumpForm(tester, db, const <TransactionModel>[]);

    await tester.tap(find.text('Salvar'));
    await _advance(tester);

    expect(find.text('Possível duplicata'), findsNothing);
    expect(await db.select(db.transactions).get(), hasLength(1));

    await _unmount(tester);
  });
}

/// Avança frames de forma limitada: o formulário mantém animações contínuas
/// depois de salvar, então `pumpAndSettle` nunca assenta.
Future<void> _advance(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
