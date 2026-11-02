import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/notifications/notification_service.dart';
import 'package:bestfin/core/providers/reminders_settings_provider.dart';

/// Lembretes de compras futuras (tabela `priorities`).
///
/// Mesmo desenho do [ReminderScheduler] de transações: o plugin só agenda
/// nativamente no Android; no Linux/desktop a decisão fica registrada em
/// `priority_reminders` e uma varredura periódica dispara o que venceu.
///
/// Os `notificationId` usam uma faixa disjunta (`0x40000000`) para não
/// colidir com os lembretes de transação (hash direto em 31 bits).
class PriorityReminderScheduler {
  PriorityReminderScheduler(this._db);

  final AppDatabase _db;

  static const _channelId = 'purchase_priorities';

  static const _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Prioridades de compra',
      channelDescription:
          'Lembretes de compras planejadas próximas da data estimada',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
    linux: LinuxNotificationDetails(),
  );

  static const int _idBase = 0x40000000;

  /// Faixa disjunta dos ids de lembretes de transação.
  static int notificationIdFor(String priorityId) =>
      _idBase | (priorityId.hashCode & 0x3fffffff);

  /// Data-alvo é uma data pura; o disparo acontece às 09:00 locais menos a
  /// antecedência configurada. Público e puro para testes.
  static DateTime computeScheduledFor(
    DateTime targetDate,
    int leadTimeMinutes,
  ) {
    final morning = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
      9,
    );
    return morning.subtract(Duration(minutes: leadTimeMinutes));
  }

  Future<void> scheduleOne(String priorityId) async {
    final row = await _db.prioritiesDao.getById(priorityId);
    final existing = await _db.priorityRemindersDao.findByPriorityId(
      priorityId,
    );
    final enabled = await _remindersEnabled();

    if (row == null ||
        !enabled ||
        row.status != 'planned' ||
        row.targetDate == null) {
      if (existing != null) await _cancelRow(existing);
      return;
    }

    final leadMinutes = await _leadTimeMinutes(row.reminderLeadTimeMinutes);
    final fireAt = computeScheduledFor(row.targetDate!, leadMinutes);

    if (existing != null &&
        existing.targetDate.isAtSameMomentAs(row.targetDate!) &&
        existing.leadTimeMinutes == leadMinutes) {
      return; // já agendado corretamente, nada mudou
    }

    if (existing != null) {
      await _safeCancel(existing.notificationId);
    }
    final notificationId =
        existing?.notificationId ?? notificationIdFor(priorityId);

    if (fireAt.isAfter(DateTime.now())) {
      if (Platform.isAndroid) {
        await notificationsPlugin.zonedSchedule(
          id: notificationId,
          title: _titleFor(row),
          body: _bodyFor(row),
          scheduledDate: tz.TZDateTime.from(fireAt, tz.local),
          notificationDetails: _notificationDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'priority:$priorityId',
        );
      }
      await _db.priorityRemindersDao.upsert(
        priorityId: priorityId,
        notificationId: notificationId,
        targetDate: row.targetDate!,
        leadTimeMinutes: leadMinutes,
        scheduledFor: fireAt,
      );
    } else {
      // A janela de antecedência já passou (item criado/editado depois do
      // horário em que o lembrete deveria disparar) — avisa na hora.
      await notificationsPlugin.show(
        id: notificationId,
        title: _titleFor(row),
        body: _bodyFor(row),
        notificationDetails: _notificationDetails,
        payload: 'priority:$priorityId',
      );
      await _db.priorityRemindersDao.upsert(
        priorityId: priorityId,
        notificationId: notificationId,
        targetDate: row.targetDate!,
        leadTimeMinutes: leadMinutes,
        scheduledFor: fireAt,
      );
      await _db.priorityRemindersDao.markFired(priorityId, DateTime.now());
    }
  }

  Future<void> cancelOne(String priorityId) async {
    final existing = await _db.priorityRemindersDao.findByPriorityId(
      priorityId,
    );
    if (existing != null) await _cancelRow(existing);
  }

  /// Cancela a notificação no SO (ignorando falhas de plugin não inicializado,
  /// ex.: TUI/CLI) e remove a marcação local.
  static Future<void> cancelNotificationSafe(
    AppDatabase db,
    String priorityId,
  ) async {
    final existing = await db.priorityRemindersDao.findByPriorityId(priorityId);
    if (existing == null) return;
    await _safeCancel(existing.notificationId);
    await db.priorityRemindersDao.deleteByPriorityId(priorityId);
  }

  /// Reavalia todos os lembretes de prioridade: agenda os que faltam, cancela
  /// os órfãos e dispara os vencidos. Chamado no boot e após mudanças.
  Future<void> reconcileAll() async {
    final enabled = await _remindersEnabled();
    if (!enabled) {
      final tracked = await _db.priorityRemindersDao.allPriorityIds();
      for (final id in tracked) {
        await cancelOne(id);
      }
      return;
    }

    final candidates = await _candidateIds();
    for (final id in candidates) {
      await scheduleOne(id);
    }

    final tracked = await _db.priorityRemindersDao.allPriorityIds();
    final candidateSet = candidates.toSet();
    for (final id in tracked) {
      if (!candidateSet.contains(id)) await cancelOne(id);
    }

    await fireDue();
  }

  /// Dispara lembretes cujo horário já passou e ainda não foram exibidos.
  Future<void> fireDue() async {
    if (!await _remindersEnabled()) return;
    final due = await _db.priorityRemindersDao.findDue(DateTime.now());
    for (final reminder in due) {
      final row = await _db.prioritiesDao.getById(reminder.priorityId);
      if (row == null || row.status != 'planned') {
        await _cancelRow(reminder);
        continue;
      }
      await notificationsPlugin.show(
        id: reminder.notificationId,
        title: _titleFor(row),
        body: _bodyFor(row),
        notificationDetails: _notificationDetails,
        payload: 'priority:${row.id}',
      );
      await _db.priorityRemindersDao.markFired(
        reminder.priorityId,
        DateTime.now(),
      );
    }
  }

  Future<List<String>> _candidateIds() async {
    final rows = await _db.select(_db.priorities).get();
    return rows
        .where((p) => p.status == 'planned' && p.targetDate != null)
        .map((p) => p.id)
        .toList();
  }

  Future<void> _cancelRow(PriorityReminder row) async {
    await _safeCancel(row.notificationId);
    await _db.priorityRemindersDao.deleteByPriorityId(row.priorityId);
  }

  static Future<void> _safeCancel(int notificationId) async {
    try {
      await notificationsPlugin.cancel(id: notificationId);
    } catch (_) {
      // Plugin não inicializado (TUI/CLI, testes) — a marcação local já
      // garante que nada será disparado por engano.
    }
  }

  String _titleFor(PurchasePriority row) => 'Compra planejada';

  String _bodyFor(PurchasePriority row) => row.name;

  Future<bool> _remindersEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kRemindersEnabledKey) ?? initialRemindersEnabled;
  }

  Future<int> _leadTimeMinutes(int? perItemMinutes) async {
    if (perItemMinutes != null) return perItemMinutes;
    final prefs = await SharedPreferences.getInstance();
    final days =
        prefs.getInt(kReminderLeadTimeDaysKey) ?? initialReminderLeadTimeDays;
    return days * 24 * 60;
  }
}
