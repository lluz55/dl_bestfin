import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `account` remota.
class AccountMerger extends RemoteMerger {
  AccountMerger(super.db);

  @override
  String get entityType => 'account';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.accounts)..where((a) => a.id.equals(id))).go();
      return;
    }

    await db
        .into(db.accounts)
        .insertOnConflictUpdate(
          AccountsCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            type: Value(row['type'] as String? ?? 'checking'),
            color: Value(row['color'] as String? ?? '#6750A4'),
            icon: Value(row['icon'] as String? ?? '984168'),
            isArchived: Value(row['is_archived'] as bool? ?? false),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
