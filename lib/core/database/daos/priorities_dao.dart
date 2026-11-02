import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/tables/priorities.dart';
import 'package:bestfin/core/database/tables/priority_categories.dart';

part 'priorities_dao.g.dart';

@DriftAccessor(tables: [Priorities, PriorityCategories])
class PrioritiesDao extends DatabaseAccessor<AppDatabase>
    with _$PrioritiesDaoMixin {
  PrioritiesDao(super.db);

  // ── Reads ──────────────────────────────────────────────────────────────────

  Stream<List<PurchasePriority>> watchAll() {
    return (select(priorities)..orderBy([
          (p) => OrderingTerm.asc(p.priority),
          (p) => OrderingTerm.asc(p.sortOrder),
          (p) => OrderingTerm.desc(p.createdAt),
        ]))
        .watch();
  }

  Stream<List<PurchasePriority>> watchByStatus(String status) {
    return (select(priorities)
          ..where((p) => p.status.equals(status))
          ..orderBy([
            (p) => OrderingTerm.asc(p.priority),
            (p) => OrderingTerm.asc(p.sortOrder),
            (p) => OrderingTerm.desc(p.createdAt),
          ]))
        .watch();
  }

  Stream<List<PurchasePriority>> watchByHorizon(String horizon) {
    return (select(priorities)
          ..where((p) => p.horizon.equals(horizon))
          ..orderBy([
            (p) => OrderingTerm.asc(p.priority),
            (p) => OrderingTerm.asc(p.sortOrder),
            (p) => OrderingTerm.desc(p.createdAt),
          ]))
        .watch();
  }

  Stream<PurchasePriority?> watchById(String id) {
    return (select(
      priorities,
    )..where((p) => p.id.equals(id))).watchSingleOrNull();
  }

  Future<PurchasePriority?> getById(String id) {
    return (select(
      priorities,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
  }

  Future<List<String>> getCategoryIds(String priorityId) async {
    final rows = await (select(
      priorityCategories,
    )..where((pc) => pc.priorityId.equals(priorityId))).get();
    return rows.map((r) => r.categoryId).toList();
  }

  Future<int> _nextSortOrder(int priority) async {
    final last =
        await (select(priorities)
              ..where((p) => p.priority.equals(priority))
              ..orderBy([(p) => OrderingTerm.desc(p.sortOrder)])
              ..limit(1))
            .getSingleOrNull();
    return (last?.sortOrder ?? -1) + 1;
  }

  // ── Writes ─────────────────────────────────────────────────────────────────

  Future<int> insertPriority(PrioritiesCompanion companion) async {
    final bucket = companion.priority.present ? companion.priority.value : 3;
    final withOrder = companion.sortOrder.present
        ? companion
        : companion.copyWith(sortOrder: Value(await _nextSortOrder(bucket)));
    final result = await into(priorities).insert(withOrder);
    await _enqueuePrioritySync(companion.id.value, 'insert');
    return result;
  }

  Future<bool> updatePriority(PrioritiesCompanion companion) async {
    final result = await update(priorities).replace(companion);
    await _enqueuePrioritySync(companion.id.value, 'update');
    return result;
  }

  Future<void> patchPriority(String id, PrioritiesCompanion companion) async {
    await (update(priorities)..where((p) => p.id.equals(id))).write(companion);
    await _enqueuePrioritySync(id, 'update');
  }

  Future<void> setPriorityCategories(
    String priorityId,
    List<String> categoryIds,
  ) async {
    await (delete(
      priorityCategories,
    )..where((pc) => pc.priorityId.equals(priorityId))).go();
    if (categoryIds.isNotEmpty) {
      await batch((b) {
        b.insertAll(
          priorityCategories,
          categoryIds
              .map(
                (categoryId) => PriorityCategoriesCompanion.insert(
                  priorityId: priorityId,
                  categoryId: categoryId,
                ),
              )
              .toList(),
        );
      });
    }
    await _enqueuePrioritySync(priorityId, 'update');
  }

  /// Reordena manualmente um bucket de prioridade (1–5).
  Future<void> reorderBucket(int priority, List<String> orderedIds) async {
    final now = DateTime.now();
    await batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.update(
          priorities,
          PrioritiesCompanion(sortOrder: Value(i), updatedAt: Value(now)),
          where: (p) =>
              p.id.equals(orderedIds[i]) & p.priority.equals(priority),
        );
      }
    });
    for (final id in orderedIds) {
      await _enqueuePrioritySync(id, 'update');
    }
  }

  Future<int> deletePriority(String id) async {
    await _enqueuePrioritySync(id, 'delete');
    return (delete(priorities)..where((p) => p.id.equals(id))).go();
  }

  Future<void> _enqueuePrioritySync(String id, String operation) async {
    final row = await getById(id);
    final categoryIds = await getCategoryIds(id);

    final payload = row == null
        ? <String, dynamic>{'id': id}
        : <String, dynamic>{
            'id': row.id,
            'name': row.name,
            'notes': row.notes,
            'estimated_min': row.estimatedMin,
            'estimated_max': row.estimatedMax,
            'horizon': row.horizon,
            'priority': row.priority,
            'sort_order': row.sortOrder,
            'target_date': row.targetDate?.toIso8601String(),
            'status': row.status,
            'account_id': row.accountId,
            'color': row.color,
            'icon': row.icon,
            'reminder_lead_time_minutes': row.reminderLeadTimeMinutes,
            'created_at': row.createdAt.toIso8601String(),
            'updated_at': row.updatedAt.toIso8601String(),
            'category_ids': categoryIds,
          };

    await db.syncQueueDao.enqueue(
      id: const Uuid().v4(),
      operation: operation,
      entityType: 'priority',
      entityId: id,
      payload: jsonEncode(payload),
    );
  }
}
