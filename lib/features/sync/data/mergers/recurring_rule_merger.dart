import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// Aplica `recurring_rule` remota. Ignorada quando a transação base não existe
/// localmente — por isso roda depois de `transaction` (ver `kSyncMergeOrder`).
class RecurringRuleMerger extends RemoteMerger {
  RecurringRuleMerger(super.db);

  @override
  String get entityType => 'recurring_rule';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.recurringRules,
    )..where((r) => r.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.recurringRules)..where((r) => r.id.equals(id))).go();
      return;
    }

    final resolvedBaseTxId = await fkOrNull(
      'transactions',
      row['base_transaction_id'] as String?,
    );
    if (resolvedBaseTxId == null) {
      debugPrint(
        '[Sync] Recurring rule $id ignorada: transação base não encontrada',
      );
      return;
    }

    await db
        .into(db.recurringRules)
        .insertOnConflictUpdate(
          RecurringRulesCompanion(
            id: Value(id),
            baseTransactionId: Value(resolvedBaseTxId),
            frequency: Value(row['frequency'] as String? ?? 'monthly'),
            interval: Value(row['interval'] as int? ?? 1),
            nextDate: Value(
              DateTime.tryParse(row['next_date'] as String? ?? '') ??
                  DateTime.now(),
            ),
            endDate: Value(DateTime.tryParse(row['end_date'] as String? ?? '')),
            status: Value(row['status'] as String? ?? 'active'),
            autoConfirm: Value(row['auto_confirm'] as bool? ?? false),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
