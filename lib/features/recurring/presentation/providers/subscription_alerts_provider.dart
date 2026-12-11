import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bestfin/features/recurring/domain/usecases/detect_subscription_changes.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

const _kDismissedKey = 'subscription_alerts_dismissed';

/// Alertas de aumento de preço e cobrança duplicada, sem os dispensados.
final subscriptionAlertsProvider =
    AsyncNotifierProvider<SubscriptionAlertsNotifier, List<SubscriptionAlert>>(
      SubscriptionAlertsNotifier.new,
    );

class SubscriptionAlertsNotifier
    extends AsyncNotifier<List<SubscriptionAlert>> {
  @override
  Future<List<SubscriptionAlert>> build() async {
    final txs = await ref.watch(allTransactionsStreamProvider.future);
    final prefs = await SharedPreferences.getInstance();
    final dismissed = (prefs.getStringList(_kDismissedKey) ?? const []).toSet();
    return detectSubscriptionChanges(txs, DateTime.now())
        .where((a) => !dismissed.contains(a.key))
        .toList();
  }

  Future<void> dismiss(SubscriptionAlert alert) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kDismissedKey) ?? <String>[];
    // Mantém só as dispensas mais recentes para a lista não crescer sem fim.
    final updated = [...list, alert.key];
    await prefs.setStringList(
      _kDismissedKey,
      updated.length > 200 ? updated.sublist(updated.length - 200) : updated,
    );
    if (!ref.mounted) return;
    state = AsyncData([
      for (final a in state.value ?? const <SubscriptionAlert>[])
        if (a.key != alert.key) a,
    ]);
  }
}
