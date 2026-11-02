import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/notifications/priority_reminder_scheduler.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `priority` remota (prioridade de compra, com as categorias
/// vinculadas) e reavalia o lembrete local.
class PriorityMerger extends RemoteMerger {
  PriorityMerger(super.db);

  @override
  String get entityType => 'priority';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.priorities,
    )..where((p) => p.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      // Cancelar no SO antes do delete em cascata da tabela de lembretes.
      await PriorityReminderScheduler.cancelNotificationSafe(db, id);
      await (db.delete(db.priorities)..where((p) => p.id.equals(id))).go();
      return;
    }

    final resolvedAccountId = await fkOrNull(
      'accounts',
      row['account_id'] as String?,
    );

    await db
        .into(db.priorities)
        .insertOnConflictUpdate(
          PrioritiesCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            notes: Value(row['notes'] as String?),
            estimatedMin: Value(row['estimated_min'] as int?),
            estimatedMax: Value(row['estimated_max'] as int?),
            horizon: Value(row['horizon'] as String? ?? 'medium'),
            priority: Value(((row['priority'] as int?) ?? 3).clamp(1, 5)),
            sortOrder: Value(row['sort_order'] as int? ?? 0),
            targetDate: Value(
              DateTime.tryParse(row['target_date'] as String? ?? ''),
            ),
            status: Value(row['status'] as String? ?? 'planned'),
            accountId: Value(resolvedAccountId),
            color: Value(row['color'] as String?),
            icon: Value(row['icon'] as String?),
            reminderLeadTimeMinutes: Value(
              row['reminder_lead_time_minutes'] as int?,
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );

    // Categorias: escrita crua (sem passar pelo DAO) para não re-enfileirar
    // um registro que acabou de chegar do pull (eco de sync).
    final categoryIds = row['category_ids'];
    if (categoryIds is List) {
      final resolvedCategoryIds = <String>[];
      for (final catId in categoryIds.whereType<String>()) {
        if (await fkOrNull('categories', catId) != null) {
          resolvedCategoryIds.add(catId);
        }
      }
      await (db.delete(
        db.priorityCategories,
      )..where((pc) => pc.priorityId.equals(id))).go();
      if (resolvedCategoryIds.isNotEmpty) {
        await db.batch((batch) {
          batch.insertAll(
            db.priorityCategories,
            resolvedCategoryIds
                .map(
                  (catId) => PriorityCategoriesCompanion.insert(
                    priorityId: id,
                    categoryId: catId,
                  ),
                )
                .toList(),
          );
        });
      }
    }

    // Reavalia o lembrete local (mudança de data/status vinda de outro
    // dispositivo). Engole falhas de plugin em CLI/TUI.
    try {
      await PriorityReminderScheduler(db).scheduleOne(id);
    } catch (_) {}
  }
}
