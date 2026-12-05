import 'package:bestfin/features/transactions/data/transaction_filters_storage.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TransactionFilters JSON', () {
    test('ida e volta preserva tudo, exceto o texto de busca', () {
      final filters = TransactionFilters(
        type: 'expense',
        accountIds: const ['a1', 'a2'],
        creditCardIds: const ['c1'],
        categoryId: 'cat-1',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31),
        query: 'uber',
      );

      final json = filters.toJson();
      expect(json.containsKey('query'), isFalse);

      final restored = TransactionFilters.fromJson(json);
      expect(restored.type, 'expense');
      expect(restored.accountIds, ['a1', 'a2']);
      expect(restored.creditCardIds, ['c1']);
      expect(restored.categoryId, 'cat-1');
      expect(restored.startDate, DateTime(2026, 1, 1));
      expect(restored.endDate, DateTime(2026, 1, 31));
      expect(restored.query, isEmpty);
    });

    test('campos inválidos viram "sem filtro"', () {
      final restored = TransactionFilters.fromJson({
        'type': 'hack',
        'accountIds': ['a1', 42, null],
        'creditCardIds': 'não é lista',
        'categoryId': '',
        'startDate': '2026-02-10',
        'endDate': '2026-02-01', // antes do início: período descartado
      });

      expect(restored.type, isNull);
      expect(restored.accountIds, ['a1']);
      expect(restored.creditCardIds, isEmpty);
      expect(restored.categoryId, isNull);
      expect(restored.startDate, isNull);
      expect(restored.endDate, isNull);
    });

    test('isEmpty considera o texto; isEmptyIgnoringQuery não', () {
      const onlyQuery = TransactionFilters(query: '  mercado ');
      expect(onlyQuery.hasQuery, isTrue);
      expect(onlyQuery.isEmpty, isFalse);
      expect(onlyQuery.isEmptyIgnoringQuery, isTrue);
      expect(onlyQuery.copyWith(clearQuery: true).isEmpty, isTrue);
      expect(const TransactionFilters(query: '   ').hasQuery, isFalse);
    });
  });

  group('persistência', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('storage tolera JSON corrompido', () async {
      SharedPreferences.setMockInitialValues({
        'transactions_filters_last_v1': '{não é json',
        'transactions_filters_saved_v1': '{"a": 1}',
      });
      const storage = TransactionFiltersStorage();
      expect(await storage.loadLast(), isNull);
      expect(await storage.loadSaved(), isEmpty);
    });

    test('último filtro é gravado sem o texto e restaurado ao abrir', () async {
      final first = ProviderContainer();
      first.read(transactionFiltersProvider);
      first
          .read(transactionFiltersProvider.notifier)
          .update((f) => f.copyWith(type: 'income', query: 'salário'));
      await pumpEventQueue();
      first.dispose();

      final second = ProviderContainer();
      addTearDown(second.dispose);
      second.read(transactionFiltersProvider);
      await pumpEventQueue();

      final restored = second.read(transactionFiltersProvider);
      expect(restored.type, 'income');
      expect(restored.query, isEmpty);
    });

    test('filtros salvos: salva sem texto, substitui pelo nome e '
        'exclui', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(savedTransactionFiltersProvider.future);
      final notifier = container.read(savedTransactionFiltersProvider.notifier);

      expect(
        await notifier.save('  ', const TransactionFilters(type: 'x')),
        isFalse,
      );
      expect(
        await notifier.save('Vazio', const TransactionFilters(query: 'abc')),
        isFalse,
        reason: 'só texto não é um filtro salvável',
      );

      expect(
        await notifier.save(
          'Mercado',
          const TransactionFilters(categoryId: 'cat-1', query: 'pão'),
        ),
        isTrue,
      );
      expect(
        await notifier.save(
          'mercado',
          const TransactionFilters(categoryId: 'cat-2'),
        ),
        isTrue,
      );

      var saved = container.read(savedTransactionFiltersProvider).value!;
      expect(saved, hasLength(1));
      expect(saved.single.filters.categoryId, 'cat-2');
      expect(saved.single.filters.query, isEmpty);

      // Persistido: um container novo lê o mesmo conteúdo.
      final other = ProviderContainer();
      addTearDown(other.dispose);
      final reloaded = await other.read(savedTransactionFiltersProvider.future);
      expect(reloaded.single.name, 'mercado');

      await notifier.delete(saved.single.id);
      saved = container.read(savedTransactionFiltersProvider).value!;
      expect(saved, isEmpty);
    });
  });
}
