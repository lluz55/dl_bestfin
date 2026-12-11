import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bestfin/core/notifications/notification_service.dart';
import 'package:bestfin/features/budgets/domain/financial_alerts.dart';
import 'package:bestfin/features/budgets/domain/models/budget_model.dart';
import 'package:bestfin/features/budgets/presentation/providers/budgets_provider.dart';
import 'package:bestfin/features/cashflow/presentation/providers/cashflow_provider.dart';

const kBudgetAlertThresholdKey = 'budget_alert_threshold_percent';
const kLowBalanceAlertDaysKey = 'low_balance_alert_days';
const _kFiredKey = 'financial_alerts_fired';

/// Opções oferecidas na UI (0 = desligado).
const kBudgetAlertThresholdOptions = [0, 50, 75, 80, 90, 100];
const kLowBalanceAlertDaysOptions = [0, 7, 15, 30];

class _IntPrefNotifier extends Notifier<int> {
  _IntPrefNotifier(this._key, this._default);

  final String _key;
  final int _default;

  @override
  int build() {
    unawaited(_load());
    return _default;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt(_key);
    if (v != null && ref.mounted) state = v;
  }

  Future<void> set(int value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, value);
  }
}

/// Porcentagem do orçamento que dispara o alerta (padrão 80%).
final budgetAlertThresholdProvider = NotifierProvider<_IntPrefNotifier, int>(
  () => _IntPrefNotifier(kBudgetAlertThresholdKey, 80),
);

/// Horizonte (dias) do alerta de saldo projetado negativo (padrão 15).
final lowBalanceAlertDaysProvider = NotifierProvider<_IntPrefNotifier, int>(
  () => _IntPrefNotifier(kLowBalanceAlertDaysKey, 15),
);

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'financial_alerts',
    'Alertas financeiros',
    channelDescription: 'Orçamento perto do limite e saldo projetado negativo',
    importance: Importance.defaultImportance,
  ),
  linux: LinuxNotificationDetails(),
);

/// Avalia os alertas e notifica os que ainda não foram mostrados.
/// Chamado na abertura do app e ao voltar do background.
Future<void> checkFinancialAlerts(Ref ref) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final threshold =
        prefs.getInt(kBudgetAlertThresholdKey) ?? 80;
    final lowDays = prefs.getInt(kLowBalanceAlertDaysKey) ?? 15;
    if (threshold == 0 && lowDays == 0) return;

    final budgets = threshold > 0
        ? await ref.watch(currentPeriodBudgetsProvider.future)
        : const <BudgetModel>[];
    final projection = lowDays > 0
        ? await ref.watch(cashFlowProjectionProvider.future)
        : null;

    final alerts = evaluateFinancialAlerts(
      budgets: budgets,
      projection: projection,
      now: DateTime.now(),
      budgetThresholdPercent: threshold,
      lowBalanceDays: lowDays,
    );
    final fired = prefs.getStringList(_kFiredKey) ?? <String>[];
    final firedSet = fired.toSet();
    final fresh = alerts.where((a) => !firedSet.contains(a.key)).toList();
    if (fresh.isEmpty) return;

    await ensureNotificationsInitialized();
    for (final a in fresh) {
      // Ids positivos já são dos lembretes de transação (0–0x3fffffff) e
      // das prioridades (0x40000000–0x7fffffff); alertas usam ids negativos.
      await notificationsPlugin.show(
        id: -1 - (a.key.hashCode & 0x3fffffff),
        title: a.title,
        body: a.body,
        notificationDetails: _details,
      );
    }
    final updated = [...fired, ...fresh.map((a) => a.key)];
    await prefs.setStringList(
      _kFiredKey,
      updated.length > 300 ? updated.sublist(updated.length - 300) : updated,
    );
  } catch (e) {
    debugPrint('[Alerts] falha ao avaliar alertas: $e');
  }
}

/// Provider de disparo único — `ref.invalidate` + `read` para reavaliar.
final financialAlertsCheckProvider = FutureProvider<void>(
  checkFinancialAlerts,
);
