import 'package:flutter/material.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/utils/icon_mapper.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';

class PriorityCard extends StatelessWidget {
  const PriorityCard({
    super.key,
    required this.priority,
    required this.onTap,
    this.onPurchase,
    this.onArchive,
    this.onDelete,
    this.dragHandle,
  });

  final PriorityModel priority;
  final VoidCallback onTap;
  final VoidCallback? onPurchase;
  final VoidCallback? onArchive;
  final VoidCallback? onDelete;
  final Widget? dragHandle;

  Color _accent(BuildContext context) {
    final hex = priority.color;
    if (hex != null && hex.startsWith('#') && hex.length == 7) {
      return Color(int.parse('FF${hex.substring(1)}', radix: 16));
    }
    return context.colorScheme.primary;
  }

  String _valueLabel() {
    final min = priority.estimatedMinInCents;
    final max = priority.estimatedMaxInCents;
    if (min == null && max == null) return 'Sem valor estimado';
    if (min != null && max != null) {
      if (min == max) return CurrencyFormatter.formatCents(min);
      return '${CurrencyFormatter.formatCents(min)} – '
          '${CurrencyFormatter.formatCents(max)}';
    }
    if (min != null) return 'A partir de ${CurrencyFormatter.formatCents(min)}';
    return 'Até ${CurrencyFormatter.formatCents(max!)}';
  }

  String? _dateLabel() {
    final date = priority.targetDate;
    if (date == null) return null;
    final days = priority.daysUntilTarget();
    if (days == null) return DateFormatter.formatDate(date);
    if (days < 0) return '${DateFormatter.formatDate(date)} · atrasado';
    if (days == 0) return '${DateFormatter.formatDate(date)} · hoje';
    if (days == 1) return '${DateFormatter.formatDate(date)} · amanhã';
    return '${DateFormatter.formatDate(date)} · em $days dias';
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final accent = _accent(context);
    final dateLabel = _dateLabel();
    final isDone = priority.status != PriorityStatus.planned;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  IconMapper.fromString(priority.icon ?? 'shopping_bag'),
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      priority.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        decoration: isDone ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _valueLabel(),
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _Badge(label: priority.horizon.label, color: accent),
                        if (dateLabel != null)
                          _Badge(
                            label: dateLabel,
                            color: priority.isOverdue()
                                ? cs.error
                                : cs.onSurfaceVariant,
                          ),
                        if (priority.status != PriorityStatus.planned)
                          _Badge(
                            label: priority.status.label,
                            color: cs.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                children: [
                  _PriorityBadge(level: priority.priority),
                  ?dragHandle,
                ],
              ),
              PopupMenuButton<String>(
                tooltip: 'Ações',
                onSelected: (value) {
                  switch (value) {
                    case 'purchase':
                      onPurchase?.call();
                      break;
                    case 'archive':
                      onArchive?.call();
                      break;
                    case 'delete':
                      onDelete?.call();
                      break;
                  }
                },
                itemBuilder: (ctx) => [
                  if (onPurchase != null && priority.isPlanned)
                    const PopupMenuItem(
                      value: 'purchase',
                      child: Text('Marcar como comprado'),
                    ),
                  if (onArchive != null && priority.isPlanned)
                    const PopupMenuItem(
                      value: 'archive',
                      child: Text('Arquivar'),
                    ),
                  if (onDelete != null)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Excluir'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: context.textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _PriorityBadge extends StatelessWidget {
  const _PriorityBadge({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Tooltip(
      message: 'Prioridade $level',
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: cs.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$level',
          style: context.textTheme.labelMedium?.copyWith(
            color: cs.onSecondaryContainer,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
