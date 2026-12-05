import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'migration_test_helper.dart';

void main() {
  final mdb = MigrationTestDb();
  setUp(mdb.setUp);
  tearDown(mdb.tearDown);

  // Banco v25 simulado pelo helper (schema atual menos o que a v26 e as
  // versões seguintes acrescentaram), com uma transação gravada antes.
  Future<void> createV25Database() => mdb.createAtVersion(
    25,
    seed: (db) async {
      final repository = TransactionRepositoryImpl(db);
      await db.accountsDao.insertAccount(
        AccountsCompanion.insert(id: 'acc-1', name: 'Conta', type: 'checking'),
      );
      await repository.createTransaction(
        date: DateTime(2026, 1, 10),
        description: 'Antes da migração',
        type: 'expense',
        amount: 1234,
        accountId: 'acc-1',
      );
      repository.dispose();
    },
  );

  test('v25 → v26 cria regras de categorização e transactions.externalId, '
      'preservando os dados', () async {
    await createV25Database();

    final db = mdb.open();
    addTearDown(db.close);

    // A migração roda até o schema atual (v26 ou posterior).
    expect(await userVersion(db), db.schemaVersion);

    expect(await columnNames(db, 'transactions'), contains('external_id'));

    final indexes = await indexNames(db);
    expect(indexes, contains('transactions_external_idx'));
    expect(indexes, contains('categorization_rules_priority_idx'));

    // Dados anteriores intactos, com a coluna nova vazia.
    final repository = TransactionRepositoryImpl(db);
    addTearDown(repository.dispose);
    final txs = await repository.watchAllTransactions().first;
    expect(txs.single.description, 'Antes da migração');
    expect(txs.single.amount, 1234);
    final stored = await db.select(db.transactions).getSingle();
    expect(stored.externalId, isNull);

    // A tabela nova aceita regras.
    final category = (await db.select(db.categories).get()).first;
    final rules = CategorizationRuleRepositoryImpl(db);
    await rules.createRule(
      pattern: 'uber',
      matchType: RuleMatchType.contains,
      targetField: RuleTargetField.description,
      categoryId: category.id,
    );
    expect((await rules.getRules()).single.pattern, 'uber');
  });
}
