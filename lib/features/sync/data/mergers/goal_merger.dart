import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `goal` remota (com as categorias vinculadas).
class GoalMerger extends RemoteMerger {
  GoalMerger(super.db);

  @override
  String get entityType => 'goal';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.goals,
    )..where((g) => g.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await db.goalsDao.deleteGoal(id);
      return;
    }

    final resolvedAccountId = await fkOrNull(
      'accounts',
      row['account_id'] as String?,
    );

    await db
        .into(db.goals)
        .insertOnConflictUpdate(
          GoalsCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            description: Value(row['description'] as String?),
            targetAmount: Value(row['target_amount'] as int? ?? 0),
            currentAmount: Value(row['current_amount'] as int? ?? 0),
            targetDate: Value(
              DateTime.tryParse(row['target_date'] as String? ?? ''),
            ),
            accountId: Value(resolvedAccountId),
            color: Value(row['color'] as String?),
            icon: Value(row['icon'] as String?),
            type: Value(row['type'] as String? ?? 'saving'),
            status: Value(row['status'] as String? ?? 'active'),
            isRecurring: Value(row['is_recurring'] as bool? ?? false),
            recurrenceFrequency: Value(row['recurrence_frequency'] as String?),
            periodStartDate: Value(
              DateTime.tryParse(row['period_start_date'] as String? ?? ''),
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );

    final categoryIds = row['category_ids'];
    if (categoryIds is List) {
      final resolvedCategoryIds = <String>[];
      for (final catId in categoryIds.cast<String>()) {
        if (await fkOrNull('categories', catId) != null) {
          resolvedCategoryIds.add(catId);
        }
      }
      await db.goalsDao.setGoalCategories(id, resolvedCategoryIds);
    }
  }
}
