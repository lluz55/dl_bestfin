import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/tables/categorization_rules.dart';

part 'categorization_rules_dao.g.dart';

@DriftAccessor(tables: [CategorizationRules])
class CategorizationRulesDao extends DatabaseAccessor<AppDatabase>
    with _$CategorizationRulesDaoMixin {
  CategorizationRulesDao(super.db);

  /// Todas as regras, na ordem em que são avaliadas (prioridade crescente).
  Stream<List<CategorizationRuleRow>> watchAllRules() {
    return (select(categorizationRules)..orderBy([
          (t) => OrderingTerm.asc(t.priority),
          (t) => OrderingTerm.asc(t.createdAt),
        ]))
        .watch();
  }

  Future<List<CategorizationRuleRow>> getAllRules() {
    return (select(categorizationRules)..orderBy([
          (t) => OrderingTerm.asc(t.priority),
          (t) => OrderingTerm.asc(t.createdAt),
        ]))
        .get();
  }

  Future<CategorizationRuleRow?> getRuleById(String id) {
    return (select(
      categorizationRules,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Próxima prioridade livre (a nova regra entra no fim da fila).
  Future<int> nextPriority() async {
    final maxPriority = categorizationRules.priority.max();
    final query = selectOnly(categorizationRules)..addColumns([maxPriority]);
    final row = await query.getSingleOrNull();
    final current = row?.read(maxPriority);
    return current == null ? 0 : current + 1;
  }

  Future<void> insertRule(CategorizationRulesCompanion rule) async {
    await into(categorizationRules).insert(rule);
    await _enqueueSync(rule.id.value, 'insert');
  }

  Future<void> updateRule(String id, CategorizationRulesCompanion rule) async {
    await (update(categorizationRules)..where((t) => t.id.equals(id))).write(
      rule.copyWith(updatedAt: Value(DateTime.now())),
    );
    await _enqueueSync(id, 'update');
  }

  /// Regrava a prioridade de cada regra conforme a posição em [orderedIds].
  Future<void> reorder(List<String> orderedIds) async {
    await transaction(() async {
      final now = DateTime.now();
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(
          categorizationRules,
        )..where((t) => t.id.equals(orderedIds[i]))).write(
          CategorizationRulesCompanion(
            priority: Value(i),
            updatedAt: Value(now),
          ),
        );
      }
    });
    for (final id in orderedIds) {
      await _enqueueSync(id, 'update');
    }
  }

  Future<void> deleteRule(String id) async {
    await (delete(categorizationRules)..where((t) => t.id.equals(id))).go();
    await _enqueueSync(id, 'delete');
  }

  Future<void> _enqueueSync(String id, String operation) async {
    final rule = await getRuleById(id);
    final payload = rule == null
        ? <String, dynamic>{'id': id}
        : <String, dynamic>{
            'id': rule.id,
            'pattern': rule.pattern,
            'match_type': rule.matchType,
            'target_field': rule.targetField,
            'transaction_type': rule.transactionType,
            'category_id': rule.categoryId,
            'entity_id': rule.entityId,
            'priority': rule.priority,
            'is_active': rule.isActive,
            'created_at': rule.createdAt.toIso8601String(),
            'updated_at': rule.updatedAt.toIso8601String(),
          };

    await db.syncQueueDao.enqueue(
      id: const Uuid().v4(),
      operation: operation,
      entityType: 'categorization_rule',
      entityId: id,
      payload: jsonEncode(payload),
    );
  }
}
