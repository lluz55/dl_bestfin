import 'package:drift/drift.dart';
import 'package:bestfin/core/database/tables/categories.dart';
import 'package:bestfin/core/database/tables/entities.dart';

/// Regras de categorização definidas pelo usuário.
///
/// Têm precedência sobre a predição estatística/LLM: quando o texto de uma
/// transação casa com [pattern], a categoria (e opcionalmente o favorecido)
/// da regra é sugerida. Avaliadas em ordem crescente de [priority].
@TableIndex(
  name: 'categorization_rules_priority_idx',
  columns: {#isActive, #priority},
)
@DataClassName('CategorizationRuleRow')
class CategorizationRules extends Table {
  TextColumn get id => text()();

  /// Texto (ou expressão regular) procurado no campo alvo.
  TextColumn get pattern => text().withLength(min: 1, max: 255)();

  /// contains | startsWith | equals | regex
  TextColumn get matchType => text().withDefault(const Constant('contains'))();

  /// description | entity
  TextColumn get targetField =>
      text().withDefault(const Constant('description'))();

  /// income | expense — null vale para os dois tipos.
  TextColumn get transactionType => text().nullable()();
  TextColumn get categoryId =>
      text().references(Categories, #id, onDelete: KeyAction.cascade)();
  TextColumn get entityId => text().nullable().references(
    Entities,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Menor valor = avaliada primeiro.
  IntColumn get priority => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
