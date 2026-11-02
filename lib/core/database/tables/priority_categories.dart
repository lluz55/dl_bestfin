import 'package:drift/drift.dart';
import 'package:bestfin/core/database/tables/categories.dart';
import 'package:bestfin/core/database/tables/priorities.dart';

/// Tabela pivô: relaciona prioridades de compra a múltiplas categorias.
@TableIndex(name: 'priority_categories_priority_idx', columns: {#priorityId})
@DataClassName('PriorityCategory')
class PriorityCategories extends Table {
  TextColumn get priorityId =>
      text().references(Priorities, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId =>
      text().references(Categories, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {priorityId, categoryId};
}
