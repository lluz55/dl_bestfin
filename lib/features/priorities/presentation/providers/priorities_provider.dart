import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/priorities/data/repositories/priority_repository.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/domain/usecases/sort_priorities.dart';

// ── Preferências persistidas (carregadas no boot em `main.dart`) ────────────

const kPrioritySortKey = 'priorities_sort';
const kPrioritySortDescendingKey = 'priorities_sort_descending';
const kPriorityHorizonFilterKey = 'priorities_horizon_filter';
const kPriorityStatusFilterKey = 'priorities_status_filter';

PrioritySort initialPrioritySort = PrioritySort.priority;
bool initialPrioritySortDescending = false;
PriorityHorizon? initialPriorityHorizonFilter;
PriorityStatus? initialPriorityStatusFilter;

/// Lê as preferências de ordenação/filtro antes do `runApp`.
Future<void> loadPriorityPreferences() async {
  final prefs = await SharedPreferences.getInstance();
  initialPrioritySort = PrioritySort.fromString(
    prefs.getString(kPrioritySortKey),
  );
  initialPrioritySortDescending =
      prefs.getBool(kPrioritySortDescendingKey) ?? false;
  final horizon = prefs.getString(kPriorityHorizonFilterKey);
  initialPriorityHorizonFilter = horizon == null
      ? null
      : PriorityHorizon.fromString(horizon);
  final status = prefs.getString(kPriorityStatusFilterKey);
  initialPriorityStatusFilter = status == null
      ? null
      : PriorityStatus.fromString(status);
}

// ── Repository ──────────────────────────────────────────────────────────────

final priorityRepositoryProvider = Provider<PriorityRepository>((ref) {
  return PriorityRepositoryImpl(ref.watch(databaseProvider));
});

// ── Streams ─────────────────────────────────────────────────────────────────

final allPrioritiesProvider = StreamProvider<List<PriorityModel>>((ref) {
  return ref.watch(priorityRepositoryProvider).watchAll();
});

final prioritiesByStatusProvider =
    StreamProvider.family<List<PriorityModel>, PriorityStatus>((ref, status) {
      return ref.watch(priorityRepositoryProvider).watchByStatus(status);
    });

final prioritiesByHorizonProvider =
    StreamProvider.family<List<PriorityModel>, PriorityHorizon>((ref, horizon) {
      return ref.watch(priorityRepositoryProvider).watchByHorizon(horizon);
    });

final priorityByIdProvider = StreamProvider.family<PriorityModel?, String>((
  ref,
  id,
) {
  return ref.watch(priorityRepositoryProvider).watchById(id);
});

// ── Estado de UI (filtros e ordenação) ──────────────────────────────────────

class PrioritySortNotifier extends Notifier<PrioritySort> {
  @override
  PrioritySort build() => initialPrioritySort;

  Future<void> set(PrioritySort value) async {
    state = value;
    initialPrioritySort = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kPrioritySortKey, value.value);
  }
}

final prioritySortProvider =
    NotifierProvider<PrioritySortNotifier, PrioritySort>(
      PrioritySortNotifier.new,
    );

class PrioritySortDescendingNotifier extends Notifier<bool> {
  @override
  bool build() => initialPrioritySortDescending;

  Future<void> set(bool value) async {
    state = value;
    initialPrioritySortDescending = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kPrioritySortDescendingKey, value);
  }
}

final prioritySortDescendingProvider =
    NotifierProvider<PrioritySortDescendingNotifier, bool>(
      PrioritySortDescendingNotifier.new,
    );

class PriorityHorizonFilterNotifier extends Notifier<PriorityHorizon?> {
  @override
  PriorityHorizon? build() => initialPriorityHorizonFilter;

  Future<void> set(PriorityHorizon? value) async {
    state = value;
    initialPriorityHorizonFilter = value;
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(kPriorityHorizonFilterKey);
    } else {
      await prefs.setString(kPriorityHorizonFilterKey, value.value);
    }
  }
}

final priorityHorizonFilterProvider =
    NotifierProvider<PriorityHorizonFilterNotifier, PriorityHorizon?>(
      PriorityHorizonFilterNotifier.new,
    );

class PriorityStatusFilterNotifier extends Notifier<PriorityStatus?> {
  @override
  PriorityStatus? build() => initialPriorityStatusFilter;

  Future<void> set(PriorityStatus? value) async {
    state = value;
    initialPriorityStatusFilter = value;
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(kPriorityStatusFilterKey);
    } else {
      await prefs.setString(kPriorityStatusFilterKey, value.value);
    }
  }
}

final priorityStatusFilterProvider =
    NotifierProvider<PriorityStatusFilterNotifier, PriorityStatus?>(
      PriorityStatusFilterNotifier.new,
    );

/// Lista final exibida: aplica filtros de horizonte/status e ordenação.
final prioritiesViewProvider = Provider<AsyncValue<List<PriorityModel>>>((ref) {
  final source = ref.watch(allPrioritiesProvider);
  final horizon = ref.watch(priorityHorizonFilterProvider);
  final status = ref.watch(priorityStatusFilterProvider);
  final sort = ref.watch(prioritySortProvider);
  final descending = ref.watch(prioritySortDescendingProvider);

  return source.whenData((items) {
    final filtered = items.where((item) {
      if (horizon != null && item.horizon != horizon) return false;
      if (status != null && item.status != status) return false;
      return true;
    }).toList();
    return sortPriorities(filtered, sort, descending: descending);
  });
});

// ── Ações ───────────────────────────────────────────────────────────────────

final markPriorityPurchasedProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return (id) => ref.read(priorityRepositoryProvider).markPurchased(id);
});

final archivePriorityProvider = Provider<Future<void> Function(String)>((ref) {
  return (id) => ref.read(priorityRepositoryProvider).archive(id);
});

final deletePriorityProvider = Provider<Future<void> Function(String)>((ref) {
  return (id) => ref.read(priorityRepositoryProvider).deletePriority(id);
});

final reorderPriorityBucketProvider =
    Provider<Future<void> Function(int, List<String>)>((ref) {
      return (priority, orderedIds) => ref
          .read(priorityRepositoryProvider)
          .reorderBucket(priority, orderedIds);
    });
