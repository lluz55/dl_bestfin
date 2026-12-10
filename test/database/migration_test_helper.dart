import 'dart:io';

import 'package:bestfin/core/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

/// Como desfazer, num banco criado no schema **atual**, o que cada versão de
/// schema acrescentou — a chave é a versão que introduziu a mudança.
///
/// Não há dumps dos schemas antigos no repositório, então um banco "antigo" é
/// simulado: cria-se o schema atual e desfazem-se, da versão mais nova para a
/// mais velha, as mudanças acima da versão desejada (ver
/// [MigrationTestDb.createAtVersion]).
///
/// **Todo bump de `schemaVersion` precisa de uma entrada aqui** e de um teste
/// `migration_vNN_test.dart` — sem a entrada, `createAtVersion` falha para
/// qualquer versão anterior, inclusive nos testes de migrações mais velhas.
const Map<int, List<String>> kSchemaDowngrades = {
  26: [
    'DROP INDEX IF EXISTS transactions_external_idx',
    'DROP INDEX IF EXISTS categorization_rules_priority_idx',
    'DROP TABLE categorization_rules',
    'ALTER TABLE transactions DROP COLUMN external_id',
  ],
  27: ['ALTER TABLE installment_plans DROP COLUMN updated_at'],
  28: [
    'DROP TABLE priority_reminders',
    'DROP TABLE priority_categories',
    'DROP TABLE priorities',
  ],
};

/// Banco SQLite em arquivo temporário para testes de migração Drift.
///
/// ```dart
/// final mdb = MigrationTestDb();
/// setUp(mdb.setUp);
/// tearDown(mdb.tearDown);
///
/// test('v25 → v26 …', () async {
///   await mdb.createAtVersion(25, seed: (db) async { … });
///   final db = mdb.open();            // roda as migrações
///   addTearDown(db.close);
///   expect(await userVersion(db), 26);
/// });
/// ```
class MigrationTestDb {
  Directory? _dir;
  late File file;

  void setUp() {
    _dir = Directory.systemTemp.createTempSync('bestfin_migration_');
    file = File('${_dir!.path}/bestfin.sqlite');
  }

  void tearDown() {
    final dir = _dir;
    if (dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// Abre o banco — na primeira abertura após [createAtVersion], o Drift roda
  /// as migrações de `user_version` até o schema atual.
  AppDatabase open() => AppDatabase.forTesting(NativeDatabase(file));

  /// Cria o banco como se tivesse sido gravado pela [version] do schema.
  ///
  /// [seed] roda com o schema atual, **antes** do downgrade: use só tabelas e
  /// colunas que já existiam em [version].
  Future<void> createAtVersion(
    int version, {
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    final db = open();
    final current = db.schemaVersion;
    try {
      // Força a criação do schema atual (onCreate) mesmo sem seed.
      await db.customSelect('SELECT 1').get();
      if (seed != null) await seed(db);
    } finally {
      await db.close();
    }

    final raw = sqlite3.open(file.path);
    try {
      for (var v = current; v > version; v--) {
        final statements = kSchemaDowngrades[v];
        if (statements == null) {
          throw StateError(
            'Sem downgrade para o schema v$v em kSchemaDowngrades '
            '(test/database/migration_test_helper.dart).',
          );
        }
        for (final sql in statements) {
          raw.execute(sql);
        }
      }
      raw.execute('PRAGMA user_version = $version');
    } finally {
      raw.dispose();
    }
  }
}

/// `PRAGMA user_version` do banco aberto.
Future<int> userVersion(AppDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version').getSingle();
  return row.data.values.single as int;
}

/// Nomes das colunas de [table].
Future<Set<String>> columnNames(AppDatabase db, String table) async {
  final rows = await db.customSelect('PRAGMA table_info($table)').get();
  return {for (final row in rows) row.data['name'] as String};
}

/// Nomes de todos os índices do banco.
Future<Set<String>> indexNames(AppDatabase db) async {
  final rows = await db
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
      .get();
  return {for (final row in rows) row.data['name'] as String};
}
