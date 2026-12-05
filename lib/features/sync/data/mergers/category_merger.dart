import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `category` remota (com os vínculos pai→filhos de `child_ids`).
class CategoryMerger extends RemoteMerger {
  CategoryMerger(super.db);

  @override
  String get entityType => 'category';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.categories)..where((c) => c.id.equals(id))).go();
      return;
    }

    await db
        .into(db.categories)
        .insertOnConflictUpdate(
          CategoriesCompanion.insert(
            id: id,
            name: row['name'] as String? ?? '',
            icon: row['icon'] as String? ?? 'category',
            color: row['color'] as String? ?? '#6750A4',
            type: row['type'] as String? ?? 'expense',
            isSystem: Value(row['is_system'] as bool? ?? false),
            parentId: Value(row['parent_id'] as String?),
            isArchived: Value(row['is_archived'] as bool? ?? false),
            description: Value(row['description'] as String?),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
          ),
        );

    final childIds = row['child_ids'];
    if (childIds is List) {
      await (db.delete(
        db.categoryParents,
      )..where((r) => r.parentCategoryId.equals(id))).go();
      for (final childId in childIds.whereType<String>()) {
        await db
            .into(db.categoryParents)
            .insertOnConflictUpdate(
              CategoryParentsCompanion.insert(
                parentCategoryId: id,
                childCategoryId: childId,
              ),
            );
      }
    }
  }
}
