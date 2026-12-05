import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:bestfin/features/transactions/data/transaction_filters_storage.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/models/transaction_delete_context.dart';
import 'package:bestfin/features/transactions/domain/usecases/collapse_transaction_groups.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transactions_bulk.dart';
import 'package:bestfin/features/transactions/domain/usecases/update_grouped_transactions.dart';
import 'package:bestfin/features/transactions/domain/usecases/update_transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/delete_transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/delete_transactions.dart';
import 'package:bestfin/features/transactions/domain/usecases/get_transactions.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/constants/transaction_types.dart';

// Repository
final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  final database = ref.watch(databaseProvider);
  final repository = TransactionRepositoryImpl(database);
  ref.onDispose(repository.dispose);
  return repository;
});

// Use cases
final createTransactionProvider = Provider<CreateTransaction>((ref) {
  return CreateTransaction(ref.watch(transactionRepositoryProvider));
});

final createTransactionsBulkProvider = Provider<CreateTransactionsBulk>((ref) {
  return CreateTransactionsBulk(ref.watch(transactionRepositoryProvider));
});

final updateGroupedTransactionsProvider = Provider<UpdateGroupedTransactions>((
  ref,
) {
  return UpdateGroupedTransactions(ref.watch(transactionRepositoryProvider));
});

final updateTransactionProvider = Provider<UpdateTransaction>((ref) {
  return UpdateTransaction(ref.watch(transactionRepositoryProvider));
});

final deleteTransactionProvider = Provider<DeleteTransaction>((ref) {
  return DeleteTransaction(ref.watch(transactionRepositoryProvider));
});

final deleteTransactionsProvider = Provider<DeleteTransactions>((ref) {
  return DeleteTransactions(ref.watch(transactionRepositoryProvider));
});

final markTransactionAsPaidProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return ref.watch(transactionRepositoryProvider).markAsPaid;
});

final getTransactionsProvider = Provider<GetTransactions>((ref) {
  return GetTransactions(ref.watch(transactionRepositoryProvider));
});

// Filtros de busca
class TransactionFilters {
  final String? type;
  final List<String> accountIds;
  final List<String> creditCardIds;
  final String? categoryId;
  final DateTime? startDate;
  final DateTime? endDate;

  /// Texto livre: casa com descrição, notas, favorecido, categoria e valor.
  /// Não é persistido entre sessões nem entra nos "filtros salvos".
  final String query;

  const TransactionFilters({
    this.type,
    this.accountIds = const [],
    this.creditCardIds = const [],
    this.categoryId,
    this.startDate,
    this.endDate,
    this.query = '',
  });

  TransactionFilters copyWith({
    String? type,
    List<String>? accountIds,
    List<String>? creditCardIds,
    String? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? query,
    bool clearType = false,
    bool clearAccounts = false,
    bool clearCreditCards = false,
    bool clearCategory = false,
    bool clearDate = false,
    bool clearQuery = false,
  }) {
    return TransactionFilters(
      type: clearType ? null : (type ?? this.type),
      accountIds: clearAccounts ? const [] : (accountIds ?? this.accountIds),
      creditCardIds: clearCreditCards
          ? const []
          : (creditCardIds ?? this.creditCardIds),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      startDate: clearDate ? null : (startDate ?? this.startDate),
      endDate: clearDate ? null : (endDate ?? this.endDate),
      query: clearQuery ? '' : (query ?? this.query),
    );
  }

  bool get hasQuery => query.trim().isNotEmpty;

  /// `true` quando nenhum filtro estrutural (tudo menos o texto) está ativo.
  bool get isEmptyIgnoringQuery =>
      type == null &&
      accountIds.isEmpty &&
      creditCardIds.isEmpty &&
      categoryId == null &&
      startDate == null &&
      endDate == null;

  bool get isEmpty => isEmptyIgnoringQuery && !hasQuery;

  /// Serialização para persistência — o texto de busca fica de fora.
  Map<String, dynamic> toJson() => {
    'type': type,
    'accountIds': accountIds,
    'creditCardIds': creditCardIds,
    'categoryId': categoryId,
    'startDate': startDate?.toIso8601String(),
    'endDate': endDate?.toIso8601String(),
  };

  /// Leitura tolerante: campo ausente ou de tipo errado vira "sem filtro".
  factory TransactionFilters.fromJson(Map<String, dynamic> json) {
    List<String> ids(Object? value) => value is List
        ? [
            for (final item in value)
              if (item is String) item,
          ]
        : const [];
    String? text(Object? value) =>
        value is String && value.isNotEmpty ? value : null;
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;

    final type = text(json['type']);
    final start = date(json['startDate']);
    final end = date(json['endDate']);
    final hasRange = start != null && end != null && !end.isBefore(start);
    return TransactionFilters(
      type: const {'income', 'expense', 'transfer'}.contains(type)
          ? type
          : null,
      accountIds: ids(json['accountIds']),
      creditCardIds: ids(json['creditCardIds']),
      categoryId: text(json['categoryId']),
      startDate: hasRange ? start : null,
      endDate: hasRange ? end : null,
    );
  }
}

final transactionFiltersStorageProvider = Provider<TransactionFiltersStorage>((
  ref,
) {
  return const TransactionFiltersStorage();
});

class TransactionFiltersNotifier extends Notifier<TransactionFilters> {
  /// Alguém já alterou os filtros nesta sessão — a restauração assíncrona do
  /// último conjunto não deve passar por cima dessa escolha.
  bool _touched = false;

  @override
  TransactionFilters build() {
    _touched = false;
    unawaited(_restoreLast());
    return const TransactionFilters();
  }

  /// Restaura o último conjunto de filtros usado (exceto o texto).
  Future<void> _restoreLast() async {
    final json = await ref.read(transactionFiltersStorageProvider).loadLast();
    if (json == null || _touched || !ref.mounted) return;
    final restored = TransactionFilters.fromJson(json);
    if (restored.isEmpty) return;
    super.state = restored;
  }

  void update(TransactionFilters Function(TransactionFilters) cb) {
    state = cb(state);
  }

  @override
  set state(TransactionFilters value) {
    _touched = true;
    super.state = value;
    unawaited(
      ref
          .read(transactionFiltersStorageProvider)
          .saveLast(value.isEmptyIgnoringQuery ? null : value.toJson()),
    );
  }
}

final transactionFiltersProvider =
    NotifierProvider<TransactionFiltersNotifier, TransactionFilters>(() {
      return TransactionFiltersNotifier();
    });

/// Conjunto de filtros nomeado pelo usuário ("filtros salvos").
class SavedTransactionFilter {
  const SavedTransactionFilter({
    required this.id,
    required this.name,
    required this.filters,
  });

  final String id;
  final String name;
  final TransactionFilters filters;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'filters': filters.toJson(),
  };

  static SavedTransactionFilter? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final filters = json['filters'];
    if (id is! String || name is! String || name.trim().isEmpty) return null;
    if (filters is! Map<String, dynamic>) return null;
    return SavedTransactionFilter(
      id: id,
      name: name,
      filters: TransactionFilters.fromJson(filters),
    );
  }
}

class SavedTransactionFiltersNotifier
    extends AsyncNotifier<List<SavedTransactionFilter>> {
  @override
  Future<List<SavedTransactionFilter>> build() async {
    final raw = await ref.read(transactionFiltersStorageProvider).loadSaved();
    return [for (final item in raw) ?SavedTransactionFilter.tryFromJson(item)];
  }

  Future<void> _persist(List<SavedTransactionFilter> saved) async {
    state = AsyncData(saved);
    await ref.read(transactionFiltersStorageProvider).saveSaved([
      for (final item in saved) item.toJson(),
    ]);
  }

  /// Salva [filters] (sem o texto) com o nome informado. Um salvo com o mesmo
  /// nome é substituído. Retorna `false` se o nome for vazio, se não houver
  /// filtro a salvar ou se o limite de salvos foi atingido.
  Future<bool> save(String name, TransactionFilters filters) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || filters.isEmptyIgnoringQuery) return false;
    final current = state.value ?? const <SavedTransactionFilter>[];
    final others = [
      for (final item in current)
        if (item.name.toLowerCase() != trimmed.toLowerCase()) item,
    ];
    if (others.length >= TransactionFiltersStorage.maxSaved) return false;
    await _persist([
      ...others,
      SavedTransactionFilter(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: trimmed.length > 40 ? trimmed.substring(0, 40) : trimmed,
        filters: filters.copyWith(clearQuery: true),
      ),
    ]);
    return true;
  }

  Future<void> delete(String id) async {
    final current = state.value ?? const <SavedTransactionFilter>[];
    await _persist([
      for (final item in current)
        if (item.id != id) item,
    ]);
  }
}

final savedTransactionFiltersProvider =
    AsyncNotifierProvider<
      SavedTransactionFiltersNotifier,
      List<SavedTransactionFilter>
    >(SavedTransactionFiltersNotifier.new);

// Stream das transações com base no filtro atual
final filteredTransactionsProvider = StreamProvider<List<TransactionModel>>((
  ref,
) {
  final getTransactions = ref.watch(getTransactionsProvider);
  final filters = ref.watch(transactionFiltersProvider);

  return getTransactions(
    type: filters.type,
    accountIds: filters.accountIds,
    creditCardIds: filters.creditCardIds,
    categoryId: filters.categoryId,
    startDate: filters.startDate,
    endDate: filters.endDate,
    query: filters.query,
  );
});

/// Membros vivos de um bloco agrupado, independente dos filtros aplicados na
/// lista — usado pela tela de detalhe do grupo (edição de cada lançamento).
final transactionGroupMembersProvider = StreamProvider.autoDispose
    .family<List<TransactionModel>, String>((ref, groupId) {
      final repository = ref.watch(transactionRepositoryProvider);
      return repository.watchTransactionsWithFilters(groupId: groupId);
    });

final transactionDeleteContextProvider =
    FutureProvider.family<TransactionDeleteContext, String>((ref, txId) {
      return ref.watch(transactionRepositoryProvider).getDeleteContext(txId);
    });

final deleteInstallmentSingleProvider = Provider<Future<void> Function(String)>(
  (ref) {
    return ref.watch(transactionRepositoryProvider).deleteInstallmentSingle;
  },
);

final deleteInstallmentFromHereProvider =
    Provider<Future<void> Function(String, String)>((ref) {
      return ref.watch(transactionRepositoryProvider).deleteInstallmentFromHere;
    });

final deleteInstallmentAllProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return ref.watch(transactionRepositoryProvider).deleteInstallmentAll;
});

final deleteRecurringBaseAndFutureProvider =
    Provider<Future<void> Function(String, String)>((ref) {
      return ref
          .watch(transactionRepositoryProvider)
          .deleteRecurringBaseAndFuture;
    });

final deleteRecurringBaseAndAllProvider =
    Provider<Future<void> Function(String, String)>((ref) {
      return ref.watch(transactionRepositoryProvider).deleteRecurringBaseAndAll;
    });

final deleteRecurringCloneAndFutureProvider =
    Provider<Future<void> Function(String, String, DateTime)>((ref) {
      return ref
          .watch(transactionRepositoryProvider)
          .deleteRecurringCloneAndFuture;
    });

// autoDispose: a chave inclui o texto digitado, então sem isso cada tecla
// deixaria uma entrada de cache presa na árvore de providers para sempre.
final recentDescriptionsProvider = FutureProvider.autoDispose
    .family<List<String>, ({String query, String? type})>((ref, params) async {
      final repository = ref.watch(transactionRepositoryProvider);
      return repository.getRecentDescriptions(
        query: params.query,
        type: params.type,
      );
    });

class GroupedTransactions {
  final Map<String, List<TransactionModel>> grouped;
  final List<String> sortedDates;
  final List<Object> flatList;
  final int totalIncomes;
  final int totalExpenses;

  const GroupedTransactions({
    required this.grouped,
    required this.sortedDates,
    required this.flatList,
    required this.totalIncomes,
    required this.totalExpenses,
  });
}

final groupedTransactionsProvider =
    Provider.autoDispose<AsyncValue<GroupedTransactions>>((ref) {
      final transactionsAsync = ref.watch(filteredTransactionsProvider);
      return transactionsAsync.whenData((transactions) {
        final Map<String, List<TransactionModel>> grouped = {};
        for (final tx in transactions) {
          final dateKey = DateFormatter.formatDate(tx.date);
          grouped.putIfAbsent(dateKey, () => []).add(tx);
        }
        final sortedDates = grouped.keys.toList();
        final List<Object> flatList = [];
        for (final dateKey in sortedDates) {
          flatList.add(dateKey);
          flatList.addAll(collapseTransactionGroups(grouped[dateKey]!));
        }

        int totalIncomes = 0;
        int totalExpenses = 0;
        for (final tx in transactions) {
          if (tx.type == TransactionType.income) {
            totalIncomes += tx.amount;
          } else if (tx.type == TransactionType.expense) {
            totalExpenses += tx.amount;
          }
        }

        return GroupedTransactions(
          grouped: grouped,
          sortedDates: sortedDates,
          flatList: flatList,
          totalIncomes: totalIncomes,
          totalExpenses: totalExpenses,
        );
      });
    });

final accountFilteredTransactionsProvider =
    StreamProvider.family<List<TransactionModel>, String>((ref, accountId) {
      final getTransactions = ref.watch(getTransactionsProvider);
      return getTransactions(accountIds: [accountId]);
    });

final accountGroupedTransactionsProvider =
    Provider.family<AsyncValue<GroupedTransactions>, String>((ref, accountId) {
      final transactionsAsync = ref.watch(
        accountFilteredTransactionsProvider(accountId),
      );
      return transactionsAsync.whenData((transactions) {
        final Map<String, List<TransactionModel>> grouped = {};
        for (final tx in transactions) {
          final dateKey = DateFormatter.formatDate(tx.date);
          grouped.putIfAbsent(dateKey, () => []).add(tx);
        }
        final sortedDates = grouped.keys.toList();
        final List<Object> flatList = [];
        for (final dateKey in sortedDates) {
          flatList.add(dateKey);
          flatList.addAll(collapseTransactionGroups(grouped[dateKey]!));
        }

        int totalIncomes = 0;
        int totalExpenses = 0;
        for (final tx in transactions) {
          if (tx.type == TransactionType.income) {
            totalIncomes += tx.amount;
          } else if (tx.type == TransactionType.expense) {
            totalExpenses += tx.amount;
          }
        }

        return GroupedTransactions(
          grouped: grouped,
          sortedDates: sortedDates,
          flatList: flatList,
          totalIncomes: totalIncomes,
          totalExpenses: totalExpenses,
        );
      });
    });

final allTransactionsStreamProvider = StreamProvider<List<TransactionModel>>((
  ref,
) {
  final repository = ref.watch(transactionRepositoryProvider);
  return repository.watchAllTransactions();
});

// ── Fila de confirmação (transações geradas por recorrências sem
// auto-confirmação — `isConfirmed == false`) ────────────────────────────────

final suggestedTransactionsProvider = StreamProvider<List<TransactionModel>>((
  ref,
) {
  return ref.watch(transactionRepositoryProvider).watchSuggestedTransactions();
});

final confirmSuggestionProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return (String id) async {
    await ref.read(transactionRepositoryProvider).confirmSuggestion(id);
  };
});

final discardSuggestionProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return (String id) async {
    await ref.read(transactionRepositoryProvider).deleteTransaction(id);
  };
});
