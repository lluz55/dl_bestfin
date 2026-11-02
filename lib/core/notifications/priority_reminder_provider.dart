import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/notifications/priority_reminder_scheduler.dart';

final priorityReminderSchedulerProvider = Provider<PriorityReminderScheduler>((
  ref,
) {
  return PriorityReminderScheduler(ref.watch(databaseProvider));
});

final priorityReminderReconcileProvider = FutureProvider<void>((ref) {
  return ref.watch(priorityReminderSchedulerProvider).reconcileAll();
});
