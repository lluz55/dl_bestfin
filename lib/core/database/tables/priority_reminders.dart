import 'package:drift/drift.dart';
import 'package:bestfin/core/database/tables/priorities.dart';

/// Lembretes de compra (device-local — nunca entram no payload de sync).
///
/// O plugin `flutter_local_notifications` não agenda nativamente no Linux;
/// por isso o agendamento é marcado aqui e disparado por varredura periódica.
@TableIndex(name: 'priority_reminders_scheduled_idx', columns: {#scheduledFor})
@DataClassName('PriorityReminder')
class PriorityReminders extends Table {
  TextColumn get priorityId =>
      text().references(Priorities, #id, onDelete: KeyAction.cascade)();

  /// Id estável usado para agendar/cancelar a notificação no SO.
  IntColumn get notificationId => integer()();

  /// Snapshot da data-alvo no momento do agendamento.
  DateTimeColumn get targetDate => dateTime()();

  /// Snapshot da antecedência usada para calcular [scheduledFor].
  IntColumn get leadTimeMinutes => integer()();

  /// Horário efetivo em que a notificação deve disparar.
  DateTimeColumn get scheduledFor => dateTime()();

  /// Preenchido quando a notificação já foi exibida.
  DateTimeColumn get firedAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {priorityId};
}
