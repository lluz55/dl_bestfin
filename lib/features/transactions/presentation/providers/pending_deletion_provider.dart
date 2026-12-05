import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/collapse_transaction_groups.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Exclusão adiada de transações, para o "Desfazer" do SnackBar.
///
/// Em vez de apagar e reinserir (o que exigiria reconstruir lançamentos da
/// partida dobrada, saldos, metas e eventos de sync), a exclusão real só
/// acontece quando o prazo de desfazer termina. Até lá os ids ficam neste
/// conjunto e as listas os escondem — o banco não é tocado, então "Desfazer"
/// é apenas tirar os ids daqui.
///
/// A exclusão é efetivada:
/// * quando a UI chama [commit] (SnackBar fechou sem "Desfazer");
/// * pelo temporizador de segurança de [schedule], mesmo que a tela que
///   iniciou a exclusão já tenha sido descartada (o provider é global);
/// * quando o app vai para segundo plano ([flush]), para não perder a
///   exclusão se o processo for encerrado.
class PendingTransactionDeletionNotifier extends Notifier<Set<String>> {
  final Map<int, _PendingBatch> _batches = {};
  final Set<Timer> _revealTimers = {};
  int _nextToken = 0;
  AppLifecycleListener? _lifecycleListener;

  @override
  Set<String> build() {
    ref.onDispose(() {
      _lifecycleListener?.dispose();
      _lifecycleListener = null;
      // O provider é global e vive enquanto o ProviderScope existir; se for
      // descartado (encerramento do app, testes) só os temporizadores são
      // cancelados — nada é excluído sem que o prazo de desfazer tenha
      // terminado. Em uso normal [flush] já efetivou tudo ao sair do app.
      for (final batch in _batches.values) {
        batch.timer.cancel();
      }
      _batches.clear();
      for (final timer in _revealTimers) {
        timer.cancel();
      }
      _revealTimers.clear();
    });
    return const <String>{};
  }

  /// Esconde [ids] das listas e agenda a exclusão real para daqui a
  /// [timeout]. Devolve o token usado por [undo] e [commit].
  int schedule(List<String> ids, {required Duration timeout}) {
    _ensureLifecycleListener();
    final token = _nextToken++;
    _batches[token] = _PendingBatch(
      ids: List.unmodifiable(ids),
      timer: Timer(timeout, () => unawaited(commit(token))),
    );
    state = {...state, ...ids};
    return token;
  }

  /// Cancela a exclusão agendada. Devolve false se ela já foi efetivada (ou
  /// está em andamento) e não pode mais ser desfeita.
  bool undo(int token) {
    final batch = _batches.remove(token);
    if (batch == null) return false;
    batch.timer.cancel();
    _reveal(batch.ids);
    return true;
  }

  /// Efetiva a exclusão agendada. Idempotente: tokens já efetivados ou
  /// desfeitos são ignorados. Devolve false se a exclusão falhou (os itens
  /// voltam a aparecer na lista).
  Future<bool> commit(int token) async {
    final batch = _batches.remove(token);
    if (batch == null) return true;
    batch.timer.cancel();
    try {
      await ref.read(deleteTransactionsProvider).call(batch.ids);
    } catch (error) {
      // Sem detalhes da transação no log — só o tipo do erro.
      debugPrint('[PendingDeletion] falha ao excluir: ${error.runtimeType}');
      if (ref.mounted) _reveal(batch.ids);
      return false;
    }
    // Os ids continuam escondidos por um instante: o stream do banco emite a
    // lista nova de forma assíncrona e, sem isso, o item piscaria de volta.
    // Ids excluídos nunca são reutilizados, então mantê-los é inofensivo.
    late final Timer revealTimer;
    revealTimer = Timer(const Duration(seconds: 2), () {
      _revealTimers.remove(revealTimer);
      if (ref.mounted) _reveal(batch.ids);
    });
    _revealTimers.add(revealTimer);
    return true;
  }

  /// Efetiva imediatamente todas as exclusões pendentes.
  Future<void> flush() async {
    for (final token in _batches.keys.toList()) {
      await commit(token);
    }
  }

  void _reveal(List<String> ids) {
    // Um id pode estar em mais de um lote só em tese; mantém escondido o que
    // ainda pertence a algum lote pendente.
    final stillPending = <String>{
      for (final batch in _batches.values) ...batch.ids,
    };
    state = {
      for (final id in state)
        if (!ids.contains(id) || stillPending.contains(id)) id,
    };
  }

  void _ensureLifecycleListener() {
    _lifecycleListener ??= AppLifecycleListener(
      onHide: () => unawaited(flush()),
      onPause: () => unawaited(flush()),
      onDetach: () => unawaited(flush()),
    );
  }
}

class _PendingBatch {
  const _PendingBatch({required this.ids, required this.timer});

  final List<String> ids;
  final Timer timer;
}

/// Ids de transações com exclusão agendada (ainda desfazível). As listas
/// devem esconder esses itens.
final pendingTransactionDeletionProvider =
    NotifierProvider<PendingTransactionDeletionNotifier, Set<String>>(
      PendingTransactionDeletionNotifier.new,
    );

/// [groupedTransactionsProvider] sem as transações com exclusão pendente —
/// é o que a lista de transações exibe. Sem exclusões pendentes devolve o
/// agrupamento original, sem custo extra.
final visibleGroupedTransactionsProvider =
    Provider.autoDispose<AsyncValue<GroupedTransactions>>((ref) {
      final groupedAsync = ref.watch(groupedTransactionsProvider);
      final pending = ref.watch(pendingTransactionDeletionProvider);
      if (pending.isEmpty) return groupedAsync;
      return groupedAsync.whenData(
        (grouped) => _withoutPending(grouped, pending),
      );
    });

GroupedTransactions _withoutPending(
  GroupedTransactions source,
  Set<String> pending,
) {
  final Map<String, List<TransactionModel>> grouped = {};
  for (final dateKey in source.sortedDates) {
    final kept = [
      for (final tx in source.grouped[dateKey] ?? const <TransactionModel>[])
        if (!pending.contains(tx.id)) tx,
    ];
    if (kept.isNotEmpty) grouped[dateKey] = kept;
  }
  // Nada escondido neste filtro (as pendentes estão fora dele).
  if (grouped.length == source.grouped.length &&
      grouped.entries.every(
        (e) => e.value.length == source.grouped[e.key]!.length,
      )) {
    return source;
  }

  final sortedDates = grouped.keys.toList();
  final List<Object> flatList = [];
  int totalIncomes = 0;
  int totalExpenses = 0;
  for (final dateKey in sortedDates) {
    final txs = grouped[dateKey]!;
    flatList.add(dateKey);
    flatList.addAll(collapseTransactionGroups(txs));
    for (final tx in txs) {
      if (tx.type == TransactionType.income) {
        totalIncomes += tx.amount;
      } else if (tx.type == TransactionType.expense) {
        totalExpenses += tx.amount;
      }
    }
  }

  return GroupedTransactions(
    grouped: grouped,
    sortedDates: sortedDates,
    flatList: flatList,
    totalIncomes: totalIncomes,
    totalExpenses: totalExpenses,
  );
}
