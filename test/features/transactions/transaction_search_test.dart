import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TransactionRepositoryImpl repository;
  late String categoryName;

  Future<Set<String>> search(String text) async {
    final txs = await repository
        .watchTransactionsWithFilters(searchText: text)
        .first;
    return {for (final tx in txs) tx.description};
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TransactionRepositoryImpl(db);

    await db.accountsDao.insertAccount(
      AccountsCompanion.insert(id: 'acc-1', name: 'Conta', type: 'checking'),
    );
    await db
        .into(db.entities)
        .insert(
          EntitiesCompanion.insert(
            id: 'ent-1',
            name: 'Mercadão Central',
            type: 'payee',
          ),
        );
    final category = (await db.select(db.categories).get()).firstWhere(
      (c) => c.type == 'expense',
    );
    categoryName = category.name;

    final date = DateTime(2026, 1, 10);
    Future<void> create(
      String description,
      int amount, {
      String? notes,
      String? entityId,
      String? categoryId,
    }) {
      return repository.createTransaction(
        date: date,
        description: description,
        type: 'expense',
        amount: amount,
        accountId: 'acc-1',
        notes: notes,
        entityId: entityId,
        categoryId: categoryId,
      );
    }

    await create('Padaria São João', 4590);
    await create('Uber', 2500, notes: 'viagem aeroporto');
    await create('Compra', 9900, entityId: 'ent-1');
    await create('Assinatura', 1000, categoryId: category.id);
    await create('100%_off', 700);
    await create('AÇAÍ NO PONTO', 1800);
  });

  tearDown(() async {
    repository.dispose();
    await db.close();
  });

  test('sem texto devolve tudo', () async {
    expect(await search(''), hasLength(6));
    expect(await search('   '), hasLength(6));
  });

  test('descrição sem diferenciar caixa nem acento', () async {
    expect(await search('padaria sao joao'), {'Padaria São João'});
    expect(await search('SÃO JOÃO'), {'Padaria São João'});
  });

  test('acentos em maiúsculas na descrição também são dobrados', () async {
    expect(await search('acai'), {'AÇAÍ NO PONTO'});
  });

  test('notas', () async {
    expect(await search('AEROPORTO'), {'Uber'});
  });

  test('nome do favorecido', () async {
    expect(await search('mercadao'), {'Compra'});
  });

  test('nome da categoria', () async {
    expect(await search(categoryName), contains('Assinatura'));
  });

  test('valor com vírgula e só dígitos', () async {
    expect(await search('45,90'), {'Padaria São João'});
    expect(await search('4590'), {'Padaria São João'});
    expect(await search('25'), {'Uber'});
  });

  test('curingas do LIKE são tratados como texto', () async {
    expect(await search('%'), {'100%_off'});
    expect(await search('_'), {'100%_off'});
  });

  test('texto que não casa com nada', () async {
    expect(await search('inexistente xyz'), isEmpty);
  });
}
