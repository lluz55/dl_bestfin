import 'package:bestfin/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'migration_test_helper.dart';

void main() {
  final mdb = MigrationTestDb();
  setUp(mdb.setUp);
  tearDown(mdb.tearDown);

  test('v27 → v28 cria as tabelas e índices de prioridades, preservando os '
      'dados', () async {
    await mdb.createAtVersion(
      27,
      seed: (db) async {
        await db.accountsDao.insertAccount(
          AccountsCompanion.insert(
            id: 'acc-1',
            name: 'Conta',
            type: 'checking',
          ),
        );
      },
    );

    final db = mdb.open();
    addTearDown(db.close);

    expect(await userVersion(db), db.schemaVersion);
    expect(
      await columnNames(db, 'priorities'),
      containsAll(<String>['id', 'name', 'horizon', 'status', 'updated_at']),
    );
    expect(
      await columnNames(db, 'priority_categories'),
      containsAll(<String>['priority_id', 'category_id']),
    );
    expect(
      await columnNames(db, 'priority_reminders'),
      contains('scheduled_for'),
    );
    expect(
      await indexNames(db),
      containsAll(<String>[
        'priorities_status_idx',
        'priorities_target_date_idx',
        'priority_categories_priority_idx',
        'priority_reminders_scheduled_idx',
      ]),
    );
    expect(await db.select(db.accounts).get(), hasLength(1));
  });
}
