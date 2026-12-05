import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';

/// Ícone discreto de sync ao lado do nome do app no cabeçalho do dashboard.
enum DashboardSyncIndicator { none, syncing, success, error }

/// Deriva o indicador do cabeçalho a partir do estado do sync: só o sync em
/// segundo plano aparece aqui (o manual tem a própria UI na tela de Sync).
final dashboardSyncIndicatorProvider = Provider<DashboardSyncIndicator>((ref) {
  final syncState = ref.watch(syncStateProvider);
  final isSyncingBg =
      syncState.status == SyncStatus.syncing && syncState.isBackground;
  if (isSyncingBg) return DashboardSyncIndicator.syncing;
  if (syncState.backgroundJustSucceeded) return DashboardSyncIndicator.success;
  if (syncState.backgroundErrorMessage != null) {
    return DashboardSyncIndicator.error;
  }
  return DashboardSyncIndicator.none;
});
