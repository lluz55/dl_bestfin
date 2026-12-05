import 'dart:io';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tempDir;
  late File dbFile;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('bestfin_migration_v26_');
    dbFile = File('${tempDir.path}/bestfin.sqlite');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // Não há dump do schema v25 no repositório, então o banco "antigo" é
  // simulado: cria-se o schema atual e desfaz-se exatamente o que a migração
  // v26 acrescenta, voltando o user_version para 25.
  Future<void> createV25Database() async {
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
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
    await db.close();

    final raw = sqlite3.open(dbFile.path);
    try {
      raw.execute('DROP INDEX IF EXISTS transactions_external_idx');
      raw.execute('DROP INDEX IF EXISTS categorization_rules_priority_idx');
      raw.execute('DROP TABLE categorization_rules');
      raw.execute('ALTER TABLE transactions DROP COLUMN external_id');
      raw.execute('PRAGMA user_version = 25');
    } finally {
      raw.dispose();
    }
  }

  test('v25 → v26 cria regras de categorização e transactions.externalId, '
      'preservando os dados', () async {
    await createV25Database();

    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    addTearDown(db.close);

    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, 26);

    final columns = await db
        .customSelect('PRAGMA table_info(transactions)')
        .get();
    expect(columns.map((row) => row.data['name']), contains('external_id'));

    final indexes = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    final indexNames = indexes.map((row) => row.data['name']).toSet();
    expect(indexNames, contains('transactions_external_idx'));
    expect(indexNames, contains('categorization_rules_priority_idx'));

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
