import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Regra de categorização do usuário. A categoria é obrigatória (FK com
/// cascade): se ainda não existe neste aparelho, a regra é ignorada — ela
/// volta a ser aplicada quando for republicada. O favorecido é opcional e
/// degrada para null.
class CategorizationRuleMerger extends RemoteMerger {
  CategorizationRuleMerger(super.db);

  @override
  String get entityType => 'categorization_rule';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.categorizationRules,
    )..where((r) => r.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(
        db.categorizationRules,
      )..where((r) => r.id.equals(id))).go();
      return;
    }

    final pattern = (row['pattern'] as String? ?? '').trim();
    final categoryId = await fkOrNull(
      'categories',
      row['category_id'] as String?,
    );
    if (pattern.isEmpty || pattern.length > 255 || categoryId == null) return;
    final entityId = await fkOrNull('entities', row['entity_id'] as String?);

    await db
        .into(db.categorizationRules)
        .insertOnConflictUpdate(
          CategorizationRulesCompanion(
            id: Value(id),
            pattern: Value(pattern),
            matchType: Value(row['match_type'] as String? ?? 'contains'),
            targetField: Value(row['target_field'] as String? ?? 'description'),
            transactionType: Value(row['transaction_type'] as String?),
            categoryId: Value(categoryId),
            entityId: Value(entityId),
            priority: Value(row['priority'] as int? ?? 0),
            isActive: Value(row['is_active'] as bool? ?? true),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
