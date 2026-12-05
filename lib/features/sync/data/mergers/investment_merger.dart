import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `investment` remoto.
class InvestmentMerger extends RemoteMerger {
  InvestmentMerger(super.db);

  @override
  String get entityType => 'investment';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.investments,
    )..where((i) => i.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.investments)..where((i) => i.id.equals(id))).go();
      return;
    }

    await db
        .into(db.investments)
        .insertOnConflictUpdate(
          InvestmentsCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            type: Value(row['type'] as String? ?? 'fixed_income'),
            investedAmount: Value(row['invested_amount'] as int? ?? 0),
            currentYield: Value(row['current_yield'] as int? ?? 0),
            maturityDate: Value(
              DateTime.tryParse(row['maturity_date'] as String? ?? ''),
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
