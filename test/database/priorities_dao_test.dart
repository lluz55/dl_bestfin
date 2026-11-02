import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import 'package:bestfin/core/database/app_database.dart';

void main() {
  late AppDatabase db;
  late String categoryId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    categoryId = const Uuid().v4();
    await db.categoriesDao.insertCategory(
      CategoriesCompanion.insert(
        id: categoryId,
        name: 'Electronics',
        icon: 'devices',
        color: 'blue',
        type: 'expense',
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('insert calcula sortOrder incremental por bucket', () async {
    final a = const Uuid().v4();
    final b = const Uuid().v4();
    final c = const Uuid().v4();

    await db.prioritiesDao.insertPriority(
      PrioritiesCompanion.insert(id: a, name: 'A', priority: const Value(2)),
    );
    await db.prioritiesDao.insertPriority(
      PrioritiesCompanion.insert(id: b, name: 'B', priority: const Value(2)),
    );
    await db.prioritiesDao.insertPriority(
      PrioritiesCompanion.insert(id: c, name: 'C', priority: const Value(1)),
    );

    expect((await db.prioritiesDao.getById(a))!.sortOrder, 0);
    expect((await db.prioritiesDao.getById(b))!.sortOrder, 1);
    expect((await db.prioritiesDao.getById(c))!.sortOrder, 0);
  });

  test('reorderBucket atualiza a ordem manual', () async {
    final a = const Uuid().v4();
    final b = const Uuid().v4();

    for (final id in [a, b]) {
      await db.prioritiesDao.insertPriority(
        PrioritiesCompanion.insert(id: id, name: id, priority: const Value(1)),
      );
    }

    await db.prioritiesDao.reorderBucket(1, [b, a]);

    expect((await db.prioritiesDao.getById(b))!.sortOrder, 0);
    expect((await db.prioritiesDao.getById(a))!.sortOrder, 1);
  });

  test('categorias são gravadas e lidas', () async {
    final id = const Uuid().v4();
    await db.prioritiesDao.insertPriority(
      PrioritiesCompanion.insert(id: id, name: 'Notebook'),
    );
    await db.prioritiesDao.setPriorityCategories(id, [categoryId]);

    expect(await db.prioritiesDao.getCategoryIds(id), [categoryId]);
  });

  test('delete remove prioridade e categorias', () async {
    final id = const Uuid().v4();
    await db.prioritiesDao.insertPriority(
      PrioritiesCompanion.insert(id: id, name: 'Notebook'),
    );
    await db.prioritiesDao.setPriorityCategories(id, [categoryId]);

    await db.prioritiesDao.deletePriority(id);

    expect(await db.prioritiesDao.getById(id), null);
    expect(await db.prioritiesDao.getCategoryIds(id), isEmpty);
  });
}
