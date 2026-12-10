import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/installments/data/repositories/installment_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'migration_test_helper.dart';

void main() {
  final mdb = MigrationTestDb();
  setUp(mdb.setUp);
  tearDown(mdb.tearDown);

  test('v26 → v27 cria installment_plans.updated_at a partir do createdAt, '
      'preservando planos e índice', () async {
    await mdb.createAtVersion(
      26,
      seed: (db) async {
        await db.accountsDao.insertAccount(
          AccountsCompanion.insert(
            id: 'acc-1',
            name: 'Conta',
            type: 'checking',
          ),
        );
        await InstallmentRepositoryImpl(db).createInstallmentPlan(
          baseDate: DateTime(2026, 3, 1),
          description: 'Notebook',
          totalAmount: 300000,
          totalInstallments: 3,
          accountId: 'acc-1',
        );
      },
    );

    final db = mdb.open();
    addTearDown(db.close);

    expect(await userVersion(db), db.schemaVersion);
    expect(await columnNames(db, 'installment_plans'), contains('updated_at'));
    expect(
      await indexNames(db),
      contains('installment_plans_origin_transaction_idx'),
    );

    // Plano anterior intacto, com a última edição = criação.
    final plan = await db.select(db.installmentPlans).getSingle();
    expect(plan.totalInstallments, 3);
    expect(plan.installmentValue, 100000);
    expect(plan.updatedAt, plan.createdAt);
    final txs = await (db.select(
      db.transactions,
    )..where((t) => t.installmentPlanId.equals(plan.id))).get();
    expect(txs, hasLength(3));

    // Planos novos recebem o default da coluna.
    await InstallmentRepositoryImpl(db).createInstallmentPlan(
      baseDate: DateTime(2026, 4, 1),
      description: 'Geladeira',
      totalAmount: 200000,
      totalInstallments: 2,
      accountId: 'acc-1',
    );
    expect(await db.select(db.installmentPlans).get(), hasLength(2));
  });
}
