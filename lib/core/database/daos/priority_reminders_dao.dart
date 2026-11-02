import 'package:drift/drift.dart';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/tables/priority_reminders.dart';

part 'priority_reminders_dao.g.dart';

@DriftAccessor(tables: [PriorityReminders])
class PriorityRemindersDao extends DatabaseAccessor<AppDatabase>
    with _$PriorityRemindersDaoMixin {
  PriorityRemindersDao(super.db);

  Future<PriorityReminder?> findByPriorityId(String priorityId) {
    return (select(
      priorityReminders,
    )..where((r) => r.priorityId.equals(priorityId))).getSingleOrNull();
  }

  Future<void> upsert({
    required String priorityId,
    required int notificationId,
    required DateTime targetDate,
    required int leadTimeMinutes,
    required DateTime scheduledFor,
  }) {
    return into(priorityReminders).insertOnConflictUpdate(
      PriorityRemindersCompanion.insert(
        priorityId: priorityId,
        notificationId: notificationId,
        targetDate: targetDate,
        leadTimeMinutes: leadTimeMinutes,
        scheduledFor: scheduledFor,
        firedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> markFired(String priorityId, DateTime firedAt) {
    return (update(
      priorityReminders,
    )..where((r) => r.priorityId.equals(priorityId))).write(
      PriorityRemindersCompanion(
        firedAt: Value(firedAt),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Lembretes cujo horário já passou e ainda não foram exibidos.
  Future<List<PriorityReminder>> findDue(DateTime now) {
    return (select(priorityReminders)..where(
          (r) => r.scheduledFor.isSmallerOrEqualValue(now) & r.firedAt.isNull(),
        ))
        .get();
  }

  Future<int> deleteByPriorityId(String priorityId) {
    return (delete(
      priorityReminders,
    )..where((r) => r.priorityId.equals(priorityId))).go();
  }

  Future<List<String>> allPriorityIds() async {
    final rows = await select(priorityReminders).get();
    return rows.map((r) => r.priorityId).toList();
  }
}
