import 'package:drift/drift.dart';
import 'package:bestfin/core/database/tables/accounts.dart';

/// Lista de compras futuras, organizada por horizonte e prioridade.
///
/// `@DataClassName('PurchasePriority')` evita colisão com o `enum Priority`
/// exportado por `flutter_local_notifications` (usado pelos schedulers).
/// `horizon`: 'short' | 'medium' | 'long'
/// `status`: 'planned' | 'purchased' | 'archived'
@TableIndex(name: 'priorities_status_idx', columns: {#status})
@TableIndex(name: 'priorities_target_date_idx', columns: {#targetDate})
@DataClassName('PurchasePriority')
class Priorities extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get notes => text().nullable()();

  /// Faixa de valor estimado, em centavos. Ambos opcionais.
  IntColumn get estimatedMin => integer().nullable()();
  IntColumn get estimatedMax => integer().nullable()();

  TextColumn get horizon =>
      text().withDefault(const Constant('medium'))(); // short | medium | long

  /// 1 = mais alta.
  IntColumn get priority => integer().withDefault(const Constant(3))();

  /// Desempate manual dentro do mesmo nível de prioridade.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get targetDate => dateTime().nullable()();

  TextColumn get status => text().withDefault(
    const Constant('planned'),
  )(); // planned | purchased | archived

  TextColumn get accountId => text().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get color => text().nullable()();
  TextColumn get icon => text().nullable()();

  /// Antecedência própria do lembrete. Nulo usa a configuração global.
  IntColumn get reminderLeadTimeMinutes => integer().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
