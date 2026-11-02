import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:bestfin/core/database/app_database.dart' as db;
import 'package:bestfin/core/database/daos/priorities_dao.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';

abstract class PriorityRepository {
  Stream<List<PriorityModel>> watchAll();
  Stream<List<PriorityModel>> watchByStatus(PriorityStatus status);
  Stream<List<PriorityModel>> watchByHorizon(PriorityHorizon horizon);
  Stream<PriorityModel?> watchById(String id);
  Future<PriorityModel?> getById(String id);
  Future<String> createPriority({
    required String name,
    String? notes,
    int? estimatedMinInCents,
    int? estimatedMaxInCents,
    required PriorityHorizon horizon,
    required int priority,
    DateTime? targetDate,
    String? accountId,
    String? color,
    String? icon,
    int? reminderLeadTimeMinutes,
    List<String> categoryIds = const [],
  });
  Future<void> updatePriority({
    required String id,
    required String name,
    String? notes,
    int? estimatedMinInCents,
    int? estimatedMaxInCents,
    required PriorityHorizon horizon,
    required int priority,
    DateTime? targetDate,
    String? accountId,
    String? color,
    String? icon,
    int? reminderLeadTimeMinutes,
    List<String> categoryIds = const [],
  });
  Future<void> markPurchased(String id);
  Future<void> archive(String id);
  Future<void> deletePriority(String id);
  Future<void> reorderBucket(int priority, List<String> orderedIds);
}

class PriorityRepositoryImpl implements PriorityRepository {
  PriorityRepositoryImpl(this._database);

  final db.AppDatabase _database;

  PrioritiesDao get _dao => _database.prioritiesDao;

  Future<PriorityModel> _toModel(db.PurchasePriority row) async {
    final categoryIds = await _dao.getCategoryIds(row.id);
    return PriorityModel.fromDb(row, categoryIds: categoryIds);
  }

  Future<List<PriorityModel>> _toModels(List<db.PurchasePriority> rows) async {
    return Future.wait(rows.map(_toModel));
  }

  @override
  Stream<List<PriorityModel>> watchAll() {
    return _dao.watchAll().asyncMap(_toModels);
  }

  @override
  Stream<List<PriorityModel>> watchByStatus(PriorityStatus status) {
    return _dao.watchByStatus(status.value).asyncMap(_toModels);
  }

  @override
  Stream<List<PriorityModel>> watchByHorizon(PriorityHorizon horizon) {
    return _dao.watchByHorizon(horizon.value).asyncMap(_toModels);
  }

  @override
  Stream<PriorityModel?> watchById(String id) {
    return _dao
        .watchById(id)
        .asyncMap((row) async => row == null ? null : _toModel(row));
  }

  @override
  Future<PriorityModel?> getById(String id) async {
    final row = await _dao.getById(id);
    return row == null ? null : _toModel(row);
  }

  @override
  Future<String> createPriority({
    required String name,
    String? notes,
    int? estimatedMinInCents,
    int? estimatedMaxInCents,
    required PriorityHorizon horizon,
    required int priority,
    DateTime? targetDate,
    String? accountId,
    String? color,
    String? icon,
    int? reminderLeadTimeMinutes,
    List<String> categoryIds = const [],
  }) async {
    final id = const Uuid().v4();
    await _dao.insertPriority(
      db.PrioritiesCompanion.insert(
        id: id,
        name: name,
        notes: Value(notes),
        estimatedMin: Value(estimatedMinInCents),
        estimatedMax: Value(estimatedMaxInCents),
        horizon: Value(horizon.value),
        priority: Value(priority),
        targetDate: Value(targetDate),
        accountId: Value(accountId),
        color: Value(color),
        icon: Value(icon),
        reminderLeadTimeMinutes: Value(reminderLeadTimeMinutes),
      ),
    );
    if (categoryIds.isNotEmpty) {
      await _dao.setPriorityCategories(id, categoryIds);
    }
    return id;
  }

  @override
  Future<void> updatePriority({
    required String id,
    required String name,
    String? notes,
    int? estimatedMinInCents,
    int? estimatedMaxInCents,
    required PriorityHorizon horizon,
    required int priority,
    DateTime? targetDate,
    String? accountId,
    String? color,
    String? icon,
    int? reminderLeadTimeMinutes,
    List<String> categoryIds = const [],
  }) async {
    await _dao.patchPriority(
      id,
      db.PrioritiesCompanion(
        name: Value(name),
        notes: Value(notes),
        estimatedMin: Value(estimatedMinInCents),
        estimatedMax: Value(estimatedMaxInCents),
        horizon: Value(horizon.value),
        priority: Value(priority),
        targetDate: Value(targetDate),
        accountId: Value(accountId),
        color: Value(color),
        icon: Value(icon),
        reminderLeadTimeMinutes: Value(reminderLeadTimeMinutes),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _dao.setPriorityCategories(id, categoryIds);
  }

  @override
  Future<void> markPurchased(String id) {
    return _dao.patchPriority(
      id,
      db.PrioritiesCompanion(
        status: const Value('purchased'),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> archive(String id) {
    return _dao.patchPriority(
      id,
      db.PrioritiesCompanion(
        status: const Value('archived'),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> deletePriority(String id) => _dao.deletePriority(id);

  @override
  Future<void> reorderBucket(int priority, List<String> orderedIds) {
    return _dao.reorderBucket(priority, orderedIds);
  }
}
