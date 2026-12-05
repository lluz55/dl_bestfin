import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/categories/data/repositories/category_repository.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/domain/usecases/create_category.dart';
import 'package:bestfin/features/categories/domain/usecases/delete_category.dart';
import 'package:bestfin/features/categories/domain/usecases/reorder_categories.dart';
import 'package:bestfin/features/categories/domain/usecases/set_category_children.dart';
import 'package:bestfin/features/categories/domain/usecases/update_category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  final database = ref.watch(databaseProvider);
  return CategoryRepositoryImpl(database);
});

final categoriesTreeProvider = StreamProvider<List<CategoryModel>>((ref) {
  return ref.watch(categoryRepositoryProvider).watchCategoriesTree();
});

final categoriesByTypeProvider =
    StreamProvider.family<List<CategoryModel>, String>((ref, type) {
      return ref
          .watch(categoryRepositoryProvider)
          .watchCategoriesTreeByType(type);
    });

/// Todas as categorias (raízes e subcategorias) indexadas por id — lookup
/// O(1) para widgets de lista, que devem observar só a própria categoria via
/// `ref.watch(allFlatCategoriesByIdProvider.select((m) => m[id]...))`.
final allFlatCategoriesByIdProvider = Provider<Map<String, CategoryModel>>((
  ref,
) {
  final tree = ref.watch(categoriesTreeProvider).value ?? [];
  // Deduplicate by ID — a subcategory can appear under multiple parents
  final Map<String, CategoryModel> byId = {};
  void visit(CategoryModel cat) {
    byId[cat.id] = cat;
    for (final child in cat.children) {
      visit(child);
    }
  }

  for (final root in tree) {
    visit(root);
  }
  return byId;
});

final allFlatCategoriesProvider = Provider<List<CategoryModel>>((ref) {
  return ref.watch(allFlatCategoriesByIdProvider).values.toList();
});

final createCategoryProvider = Provider<CreateCategory>((ref) {
  return CreateCategory(ref.watch(categoryRepositoryProvider));
});

final updateCategoryProvider = Provider<UpdateCategory>((ref) {
  return UpdateCategory(ref.watch(categoryRepositoryProvider));
});

final setCategoryChildrenProvider = Provider<SetCategoryChildren>((ref) {
  return SetCategoryChildren(ref.watch(categoryRepositoryProvider));
});

final deleteCategoryProvider = Provider<DeleteCategory>((ref) {
  return DeleteCategory(ref.watch(categoryRepositoryProvider));
});

final reorderCategoriesProvider = Provider<ReorderCategories>((ref) {
  return ReorderCategories(ref.watch(categoryRepositoryProvider));
});
