import 'package:bestfin/core/database/app_database.dart' as db;
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/providers/entity_creation_decider.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/core/widgets/entity_autocomplete.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _existingId = 'existing-mercado-x';

Future<db.AppDatabase> _openDatabase() async {
  final database = db.AppDatabase.forTesting(NativeDatabase.memory());
  await database.entitiesDao.insertEntity(
    db.EntitiesCompanion.insert(
      id: _existingId,
      name: 'Mercado X',
      type: 'payee',
      category: const Value('supermarket'),
    ),
  );
  return database;
}

Future<void> _pumpAutocomplete(
  WidgetTester tester,
  db.AppDatabase database,
  void Function(db.Entity?) onSelected,
) async {
  final entities = await _allEntities(database);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        // Stream fixo: o teste não depende do stream do Drift (que agenda um
        // timer de fechamento ao desmontar a árvore) e a lista de entidades é
        // exatamente a semeada no banco.
        allEntitiesProvider.overrideWith((ref) => Stream.value(entities)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: EntityAutocomplete(
              selectedEntityId: null,
              entityType: 'payee',
              onEntitySelected: onSelected,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _typeAndSubmit(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<List<db.Entity>> _allEntities(db.AppDatabase database) {
  return database.select(database.entities).get();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('decideEntityCreation', () {
    const merged = EntityRef(id: 'e1', name: 'Mercado X', type: 'payee');

    test('sem candidato ≥ 0,85 segue para criação', () async {
      final decision = await decideEntityCreation(
        name: 'Padaria Central',
        type: 'payee',
        entities: const [merged],
        confirmUseExisting: (_) async => fail('não deveria perguntar'),
      );

      expect(decision.usesExisting, isFalse);
      expect(decision.existing, isNull);
    });

    test('aceitar devolve a entidade existente', () async {
      final decision = await decideEntityCreation(
        name: 'MERCADO X LTDA',
        type: 'payee',
        entities: const [merged],
        confirmUseExisting: (_) async => true,
      );

      expect(decision.usesExisting, isTrue);
      expect(decision.existing?.id, 'e1');
    });

    test('recusar segue para criação', () async {
      final decision = await decideEntityCreation(
        name: 'MERCADO X LTDA',
        type: 'payee',
        entities: const [merged],
        confirmUseExisting: (_) async => false,
      );

      expect(decision.usesExisting, isFalse);
    });
  });

  group('EntityAutocomplete — favorecido parecido', () {
    testWidgets('aceitar a oferta usa a entidade existente', (tester) async {
      final database = await _openDatabase();
      addTearDown(database.close);
      db.Entity? selected;

      await _pumpAutocomplete(tester, database, (entity) => selected = entity);
      await _typeAndSubmit(tester, 'MERCADO X LTDA');

      expect(find.text('Usar "Mercado X" (já cadastrado)?'), findsOneWidget);

      await tester.tap(find.text('Usar existente'));
      await tester.pumpAndSettle();

      expect(selected?.id, _existingId);
      expect((await _allEntities(database)), hasLength(1));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Mercado X',
      );
    });

    testWidgets('recusar a oferta cria a nova entidade', (tester) async {
      final database = await _openDatabase();
      addTearDown(database.close);
      db.Entity? selected;

      await _pumpAutocomplete(tester, database, (entity) => selected = entity);
      await _typeAndSubmit(tester, 'MERCADO X LTDA');

      expect(find.text('Usar "Mercado X" (já cadastrado)?'), findsOneWidget);

      await tester.tap(find.text('Criar novo mesmo assim'));
      await tester.pumpAndSettle();

      // Categoria do favorecido continua obrigatória ao criar.
      await tester.tap(find.text('Loja/Mercado'));
      await tester.pumpAndSettle();

      final entities = await _allEntities(database);
      expect(entities, hasLength(2));
      expect(selected?.name, 'MERCADO X LTDA');
      expect(selected?.type, 'payee');
      expect(selected?.category, 'store');
      expect(entities.map((e) => e.id), contains(selected?.id));
    });

    testWidgets('nome sem candidato não mostra oferta e cria direto', (
      tester,
    ) async {
      final database = await _openDatabase();
      addTearDown(database.close);
      db.Entity? selected;

      await _pumpAutocomplete(tester, database, (entity) => selected = entity);
      await _typeAndSubmit(tester, 'Padaria Central');

      expect(find.textContaining('já cadastrado'), findsNothing);

      await tester.tap(find.text('Loja/Mercado'));
      await tester.pumpAndSettle();

      expect(selected?.name, 'Padaria Central');
      expect(await _allEntities(database), hasLength(2));
    });
  });
}
