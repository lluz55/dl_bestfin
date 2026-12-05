/// Como o [CategorizationRule.pattern] é comparado com o texto alvo.
enum RuleMatchType {
  contains('contains', 'Contém'),
  startsWith('startsWith', 'Começa com'),
  equals('equals', 'É igual a'),
  regex('regex', 'Expressão regular');

  const RuleMatchType(this.id, this.label);

  final String id;
  final String label;

  static RuleMatchType fromId(String? id) {
    for (final value in RuleMatchType.values) {
      if (value.id == id) return value;
    }
    return RuleMatchType.contains;
  }
}

/// Campo da transação em que a regra procura o padrão.
enum RuleTargetField {
  description('description', 'Descrição'),
  entity('entity', 'Favorecido/pagador');

  const RuleTargetField(this.id, this.label);

  final String id;
  final String label;

  static RuleTargetField fromId(String? id) {
    for (final value in RuleTargetField.values) {
      if (value.id == id) return value;
    }
    return RuleTargetField.description;
  }
}

/// Regra de categorização definida pelo usuário.
///
/// Quando o campo [targetField] de uma transação casa com [pattern] (segundo
/// [matchType]), a categoria [categoryId] — e, se definido, o favorecido
/// [entityId] — é sugerida com precedência sobre a predição estatística.
class CategorizationRule {
  const CategorizationRule({
    required this.id,
    required this.pattern,
    this.matchType = RuleMatchType.contains,
    this.targetField = RuleTargetField.description,
    this.transactionType,
    required this.categoryId,
    this.entityId,
    this.priority = 0,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String pattern;
  final RuleMatchType matchType;
  final RuleTargetField targetField;

  /// `income` | `expense`; `null` vale para os dois.
  final String? transactionType;
  final String categoryId;
  final String? entityId;

  /// Menor valor = avaliada primeiro.
  final int priority;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  CategorizationRule copyWith({
    String? pattern,
    RuleMatchType? matchType,
    RuleTargetField? targetField,
    String? transactionType,
    bool clearTransactionType = false,
    String? categoryId,
    String? entityId,
    bool clearEntity = false,
    int? priority,
    bool? isActive,
  }) {
    return CategorizationRule(
      id: id,
      pattern: pattern ?? this.pattern,
      matchType: matchType ?? this.matchType,
      targetField: targetField ?? this.targetField,
      transactionType: clearTransactionType
          ? null
          : (transactionType ?? this.transactionType),
      categoryId: categoryId ?? this.categoryId,
      entityId: clearEntity ? null : (entityId ?? this.entityId),
      priority: priority ?? this.priority,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
