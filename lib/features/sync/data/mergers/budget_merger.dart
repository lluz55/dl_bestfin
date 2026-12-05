import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';

/// Aplica `budget` remoto (formato novo `category_ids` e legado `category_id`).
class BudgetMerger extends RemoteMerger {
  BudgetMerger(super.db);

  @override
  String get entityType => 'budget';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.budgets,
    )..where((b) => b.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.budgets)..where((b) => b.id.equals(id))).go();
      return;
    }

    final name = row['name'] as String? ?? 'Orçamento';

    // Suportar formato legado (category_id) e novo (category_ids).
    final categoryIdsRaw = row['category_ids'] as List<dynamic>?;
    final legacyCategoryId = row['category_id'] as String?;
    List<String> categoryIds;
    if (categoryIdsRaw != null) {
      categoryIds = categoryIdsRaw.cast<String>();
    } else if (legacyCategoryId != null) {
      categoryIds = [legacyCategoryId];
    } else {
      categoryIds = [];
    }

    // Validar que todas as categorias existem.
    final validCategoryIds = <String>[];
    for (final catId in categoryIds) {
      final resolved = await fkOrNull('categories', catId);
      if (resolved != null) validCategoryIds.add(resolved);
    }

    await db
        .into(db.budgets)
        .insertOnConflictUpdate(
          BudgetsCompanion(
            id: Value(id),
            name: Value(name),
            year: Value(row['year'] as int? ?? DateTime.now().year),
            month: Value(row['month'] as int? ?? DateTime.now().month),
            amount: Value(row['amount'] as int? ?? 0),
            rolloverAmount: Value(row['rollover_amount'] as int? ?? 0),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );

    // Sincronizar categorias na tabela pivô.
    await (db.delete(
      db.budgetCategories,
    )..where((bc) => bc.budgetId.equals(id))).go();
    if (validCategoryIds.isNotEmpty) {
      await db.batch((batch) {
        batch.insertAll(
          db.budgetCategories,
          validCategoryIds
              .map(
                (catId) => BudgetCategoriesCompanion.insert(
                  budgetId: id,
                  categoryId: catId,
                ),
              )
              .toList(),
        );
      });
    }
  }
}
