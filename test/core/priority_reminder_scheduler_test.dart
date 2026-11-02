import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/core/notifications/priority_reminder_scheduler.dart';

void main() {
  group('PriorityReminderScheduler.computeScheduledFor', () {
    test('dispara às 09:00 locais no dia sem antecedência', () {
      final result = PriorityReminderScheduler.computeScheduledFor(
        DateTime(2026, 3, 10),
        0,
      );
      expect(result, DateTime(2026, 3, 10, 9));
    });

    test('subtrai a antecedência em minutos', () {
      final result = PriorityReminderScheduler.computeScheduledFor(
        DateTime(2026, 3, 10),
        1440,
      );
      expect(result, DateTime(2026, 3, 9, 9));
    });

    test('antecedência de uma semana cruza o mês', () {
      final result = PriorityReminderScheduler.computeScheduledFor(
        DateTime(2026, 3, 3),
        10080,
      );
      expect(result, DateTime(2026, 2, 24, 9));
    });
  });

  test('notificationId fica na faixa disjunta de transações', () {
    final ids = [
      PriorityReminderScheduler.notificationIdFor('a'),
      PriorityReminderScheduler.notificationIdFor('b'),
      PriorityReminderScheduler.notificationIdFor('uuid-1234'),
    ];
    for (final id in ids) {
      // Faixa de prioridades: 0x40000000–0x7fffffff (30 bits altos).
      expect(id & 0x40000000, 0x40000000);
      expect(id & ~0x7fffffff, 0);
    }
  });
}
