import 'package:bestfin/core/database/app_database.dart' as db;
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

abstract class CategorizationRuleRepository {
  Stream<List<CategorizationRule>> watchRules();
  Future<List<CategorizationRule>> getRules();

  /// Cria a regra no fim da fila de prioridade. Lança [ArgumentError] se o
  /// padrão for inválido.
  Future<String> createRule({
    required String pattern,
    required RuleMatchType matchType,
    required RuleTargetField targetField,
    String? transactionType,
    required String categoryId,
    String? entityId,
    bool isActive = true,
  });
  Future<void> updateRule(CategorizationRule rule);
  Future<void> setActive(String id, bool isActive);
  Future<void> reorder(List<String> orderedIds);
  Future<void> deleteRule(String id);

  /// Aplica [categoryId] às transações [transactionIds] (ação "aplicar às
  /// existentes"), enfileirando o sync de cada uma.
  Future<void> applyCategoryToTransactions(
    List<String> transactionIds,
    String categoryId,
  );
}

class CategorizationRuleRepositoryImpl implements CategorizationRuleRepository {
  CategorizationRuleRepositoryImpl(
    this._database, {
    this.onTransactionsChanged,
  });

  final db.AppDatabase _database;

  /// Chamado com os ids alterados por [applyCategoryToTransactions], para o
  /// chamador enfileirar o sync das transações (o payload vive no repositório
  /// de transações).
  final Future<void> Function(List<String> ids)? onTransactionsChanged;

  /// Converte a linha do Drift no modelo de domínio. Público para leitores
  /// que só precisam das regras (importação de PDF, CLI) sem instanciar o
  /// repositório inteiro.
  static CategorizationRule fromRow(db.CategorizationRuleRow row) {
    return CategorizationRule(
      id: row.id,
      pattern: row.pattern,
      matchType: RuleMatchType.fromId(row.matchType),
      targetField: RuleTargetField.fromId(row.targetField),
      transactionType: row.transactionType,
      categoryId: row.categoryId,
      entityId: row.entityId,
      priority: row.priority,
      isActive: row.isActive,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  static String? _normalizeType(String? type) {
    return type == 'income' || type == 'expense' ? type : null;
  }

  static void _validate(String pattern, RuleMatchType matchType) {
    final error = validateRulePattern(pattern, matchType);
    if (error != null) throw ArgumentError(error);
  }

  @override
  Stream<List<CategorizationRule>> watchRules() {
    return _database.categorizationRulesDao.watchAllRules().map(
      (rows) => rows.map(fromRow).toList(),
    );
  }

  @override
  Future<List<CategorizationRule>> getRules() async {
    final rows = await _database.categorizationRulesDao.getAllRules();
    return rows.map(fromRow).toList();
  }

  @override
  Future<String> createRule({
    required String pattern,
    required RuleMatchType matchType,
    required RuleTargetField targetField,
    String? transactionType,
    required String categoryId,
    String? entityId,
    bool isActive = true,
  }) async {
    _validate(pattern, matchType);
    final id = const Uuid().v4();
    final priority = await _database.categorizationRulesDao.nextPriority();
    await _database.categorizationRulesDao.insertRule(
      db.CategorizationRulesCompanion.insert(
        id: id,
        pattern: pattern.trim(),
        matchType: Value(matchType.id),
        targetField: Value(targetField.id),
        transactionType: Value(_normalizeType(transactionType)),
        categoryId: categoryId,
        entityId: Value(entityId),
        priority: Value(priority),
        isActive: Value(isActive),
      ),
    );
    return id;
  }

  @override
  Future<void> updateRule(CategorizationRule rule) async {
    _validate(rule.pattern, rule.matchType);
    await _database.categorizationRulesDao.updateRule(
      rule.id,
      db.CategorizationRulesCompanion(
        pattern: Value(rule.pattern.trim()),
        matchType: Value(rule.matchType.id),
        targetField: Value(rule.targetField.id),
        transactionType: Value(_normalizeType(rule.transactionType)),
        categoryId: Value(rule.categoryId),
        entityId: Value(rule.entityId),
        isActive: Value(rule.isActive),
      ),
    );
  }

  @override
  Future<void> setActive(String id, bool isActive) {
    return _database.categorizationRulesDao.updateRule(
      id,
      db.CategorizationRulesCompanion(isActive: Value(isActive)),
    );
  }

  @override
  Future<void> reorder(List<String> orderedIds) {
    return _database.categorizationRulesDao.reorder(orderedIds);
  }

  @override
  Future<void> deleteRule(String id) {
    return _database.categorizationRulesDao.deleteRule(id);
  }

  @override
  Future<void> applyCategoryToTransactions(
    List<String> transactionIds,
    String categoryId,
  ) async {
    if (transactionIds.isEmpty) return;
    await _database.transaction(
      () => _database.transactionsDao.setCategoryForTransactions(
        transactionIds,
        categoryId,
      ),
    );
    await onTransactionsChanged?.call(transactionIds);
  }
}
