import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/notifications/priority_reminder_provider.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/presentation/providers/priorities_provider.dart';
import 'package:bestfin/features/priorities/presentation/widgets/priority_card.dart';
import 'package:bestfin/features/priorities/presentation/widgets/purchase_priority_dialog.dart';

class PrioritiesListScreen extends ConsumerStatefulWidget {
  const PrioritiesListScreen({super.key});

  @override
  ConsumerState<PrioritiesListScreen> createState() =>
      _PrioritiesListScreenState();
}

class _PrioritiesListScreenState extends ConsumerState<PrioritiesListScreen> {
  Future<void> _delete(PriorityModel priority) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir prioridade?'),
        content: Text(
          'A compra "${priority.name}" será removida permanentemente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(priorityReminderSchedulerProvider).cancelOne(priority.id);
    await ref.read(deletePriorityProvider)(priority.id);
  }

  Future<void> _archive(PriorityModel priority) async {
    await ref.read(archivePriorityProvider)(priority.id);
    await ref.read(priorityReminderSchedulerProvider).cancelOne(priority.id);
  }

  Future<void> _purchase(PriorityModel priority) {
    return showPurchasePriorityDialog(context, ref, priority);
  }

  Future<void> _onReorder(List<_Row> rows, int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;

    final moved = rows[oldIndex];
    final target = rows[newIndex];
    final movedItem = moved.item;
    final targetItem = target.item;

    if (movedItem == null) {
      setState(() {});
      return;
    }

    if (targetItem == null) {
      // Soltar sobre o header do próprio bucket move para o topo do bucket.
      if (target.headerPriority != movedItem.priority) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Arraste apenas dentro do mesmo nível de prioridade.',
            ),
          ),
        );
        setState(() {});
        return;
      }
    } else if (targetItem.priority != movedItem.priority) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Arraste apenas dentro do mesmo nível de prioridade.'),
        ),
      );
      setState(() {});
      return;
    }

    final all = ref.read(allPrioritiesProvider).value ?? const [];
    final bucket = all.where((p) => p.priority == movedItem.priority).toList();
    final ids = bucket.map((p) => p.id).toList();
    final oldPos = ids.indexOf(movedItem.id);
    var targetPos = targetItem == null ? 0 : ids.indexOf(targetItem.id);
    if (oldPos < 0 || targetPos < 0) return;
    ids.removeAt(oldPos);
    if (oldPos < targetPos) targetPos -= 1;
    ids.insert(targetPos, movedItem.id);

    await ref.read(reorderPriorityBucketProvider)(movedItem.priority, ids);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(prioritiesViewProvider);
    final horizonFilter = ref.watch(priorityHorizonFilterProvider);
    final sort = ref.watch(prioritySortProvider);
    final descending = ref.watch(prioritySortDescendingProvider);
    final statusFilter = ref.watch(priorityStatusFilterProvider);

    return Scaffold(
      appBar: AppPageAppBar(
        title: 'Prioridades',
        infoDescription:
            'Lista de compras futuras organizadas por horizonte (curto, '
            'médio e longo prazo). Cada item pode ter faixa de valor '
            'estimado, data prevista e lembrete próprio.',
        infoFeatures: const [
          'Filtre por horizonte e status',
          'Ordene por prioridade, data ou valor',
          'Arraste para reordenar dentro do mesmo nível',
          'Marque como comprado e lance a despesa',
        ],
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Filtrar por status',
            icon: const Icon(Icons.filter_alt_outlined),
            onSelected: (value) {
              ref
                  .read(priorityStatusFilterProvider.notifier)
                  .set(
                    value == 'all' ? null : PriorityStatus.fromString(value),
                  );
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'all', child: Text('Todos os status')),
              for (final status in PriorityStatus.values)
                PopupMenuItem(value: status.value, child: Text(status.label)),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Nova prioridade',
            onPressed: () => context.push('/priorities/new'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todas'),
                  selected: horizonFilter == null,
                  onSelected: (_) => ref
                      .read(priorityHorizonFilterProvider.notifier)
                      .set(null),
                ),
                for (final horizon in PriorityHorizon.values)
                  ChoiceChip(
                    label: Text(horizon.label.split(' ').first),
                    selected: horizonFilter == horizon,
                    onSelected: (_) => ref
                        .read(priorityHorizonFilterProvider.notifier)
                        .set(horizon),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<PrioritySort>(
                    initialValue: sort,
                    decoration: InputDecoration(
                      labelText: 'Ordenar por',
                      isDense: true,
                      prefixIcon: const Icon(Icons.sort_rounded),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    items: [
                      for (final option in PrioritySort.values)
                        DropdownMenuItem(
                          value: option,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      ref.read(prioritySortProvider.notifier).set(value);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                if (sort != PrioritySort.priority)
                  IconButton.filledTonal(
                    tooltip: descending ? 'Decrescente' : 'Crescente',
                    icon: Icon(
                      descending
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                    ),
                    onPressed: () {
                      ref
                          .read(prioritySortDescendingProvider.notifier)
                          .set(!descending);
                    },
                  ),
              ],
            ),
          ),
          if (statusFilter != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Chip(
                    label: Text('Status: ${statusFilter.label}'),
                    onDeleted: () {
                      ref.read(priorityStatusFilterProvider.notifier).set(null);
                    },
                  ),
                ],
              ),
            ),
          Expanded(
            child: async.when(
              loading: () => const AppLoadingIndicator(),
              error: (error, stackTrace) => AppErrorState(
                error: error,
                stackTrace: stackTrace,
                onRetry: () => ref.invalidate(allPrioritiesProvider),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.playlist_add_check_rounded,
                    title: 'Nenhuma prioridade',
                    description:
                        'Planeje compras futuras e organize por curto, médio '
                        'e longo prazo.',
                    actionLabel: 'Adicionar prioridade',
                    onAction: () => context.push('/priorities/new'),
                  );
                }

                if (sort == PrioritySort.priority) {
                  final rows = _buildRows(items);
                  return ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: rows.length,
                    onReorder: (oldIndex, newIndex) =>
                        _onReorder(rows, oldIndex, newIndex),
                    itemBuilder: (ctx, index) {
                      final row = rows[index];
                      final item = row.item;
                      if (item == null) {
                        return Padding(
                          key: ValueKey('header-${row.headerPriority}'),
                          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                          child: Text(
                            'Prioridade ${row.headerPriority}',
                            style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      }
                      return Padding(
                        key: ValueKey(item.id),
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: PriorityCard(
                          priority: item,
                          onTap: () => context.push('/priorities/${item.id}'),
                          onPurchase: () => _purchase(item),
                          onArchive: () => _archive(item),
                          onDelete: () => _delete(item),
                          dragHandle: ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Icon(Icons.drag_handle_rounded, size: 18),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: items.length,
                  itemBuilder: (ctx, index) {
                    final item = items[index];
                    return PriorityCard(
                      priority: item,
                      onTap: () => context.push('/priorities/${item.id}'),
                      onPurchase: () => _purchase(item),
                      onArchive: () => _archive(item),
                      onDelete: () => _delete(item),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Nova prioridade',
        onPressed: () => context.push('/priorities/new'),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }

  List<_Row> _buildRows(List<PriorityModel> items) {
    final rows = <_Row>[];
    int? currentPriority;
    for (final item in items) {
      if (currentPriority != item.priority) {
        currentPriority = item.priority;
        rows.add(_Row.header(currentPriority));
      }
      rows.add(_Row.item(item));
    }
    return rows;
  }
}

class _Row {
  _Row.header(this.headerPriority) : item = null;
  _Row.item(PriorityModel this.item) : headerPriority = null;

  final int? headerPriority;
  final PriorityModel? item;
}
