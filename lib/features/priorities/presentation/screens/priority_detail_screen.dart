import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/notifications/priority_reminder_provider.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/utils/icon_mapper.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/presentation/providers/priorities_provider.dart';
import 'package:bestfin/features/priorities/presentation/widgets/purchase_priority_dialog.dart';

class PriorityDetailScreen extends ConsumerWidget {
  const PriorityDetailScreen({super.key, required this.priorityId});

  final String priorityId;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PriorityModel priority,
  ) async {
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
    if (context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(priorityByIdProvider(priorityId));
    final cs = context.colorScheme;

    return async.when(
      loading: () => const Scaffold(body: AppLoadingIndicator()),
      error: (error, stackTrace) => Scaffold(
        appBar: const AppPageAppBar(title: 'Prioridade'),
        body: AppErrorState(
          error: error,
          stackTrace: stackTrace,
          onRetry: () => ref.invalidate(priorityByIdProvider(priorityId)),
        ),
      ),
      data: (priority) {
        if (priority == null) {
          return Scaffold(
            appBar: const AppPageAppBar(title: 'Prioridade'),
            body: const Center(child: Text('Prioridade não encontrada.')),
          );
        }
        final accent = _hex(priority.color) ?? cs.primary;
        final account = ref
            .watch(activeAccountsProvider)
            .where((a) => a.id == priority.accountId)
            .firstOrNull;
        final categories = ref.watch(allFlatCategoriesProvider);
        final categoryNames = priority.categoryIds
            .map(
              (id) => categories
                  .where((c) => c.id == id)
                  .map((c) => c.displayName)
                  .firstOrNull,
            )
            .whereType<String>()
            .toList();

        return Scaffold(
          appBar: AppPageAppBar(
            title: priority.name,
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Editar',
                onPressed: () =>
                    context.push('/priorities/edit', extra: priority),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: 'Excluir',
                onPressed: () => _delete(context, ref, priority),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      IconMapper.fromString(priority.icon ?? 'shopping_bag'),
                      color: accent,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          priority.horizon.label,
                          style: context.textTheme.titleMedium?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Prioridade ${priority.priority} · ${priority.status.label}',
                          style: context.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _InfoTile(
                icon: Icons.payments_outlined,
                label: 'Valor estimado',
                value: _valueLabel(priority),
              ),
              _InfoTile(
                icon: Icons.event_outlined,
                label: 'Data estimada',
                value: _dateLabel(priority),
              ),
              _InfoTile(
                icon: Icons.notifications_active_outlined,
                label: 'Lembrete',
                value: priority.reminderLeadTimeMinutes == null
                    ? 'Padrão do app'
                    : _leadLabel(priority.reminderLeadTimeMinutes!),
              ),
              if (account != null)
                _InfoTile(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Conta prevista',
                  value: account.name,
                ),
              if (categoryNames.isNotEmpty)
                _InfoTile(
                  icon: Icons.category_outlined,
                  label: 'Categorias',
                  value: categoryNames.join(', '),
                ),
              if (priority.notes != null && priority.notes!.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Observações',
                  style: context.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(priority.notes!, style: context.textTheme.bodyMedium),
              ],
              const SizedBox(height: 28),
              if (priority.isPlanned)
                AppButton(
                  label: 'Marcar como comprado',
                  icon: Icons.shopping_cart_checkout_rounded,
                  expanded: true,
                  onPressed: () =>
                      showPurchasePriorityDialog(context, ref, priority),
                ),
              if (priority.isPlanned) ...[
                const SizedBox(height: 10),
                AppButton(
                  label: 'Arquivar',
                  variant: AppButtonVariant.outlined,
                  expanded: true,
                  onPressed: () async {
                    await ref.read(archivePriorityProvider)(priority.id);
                    await ref
                        .read(priorityReminderSchedulerProvider)
                        .cancelOne(priority.id);
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Color? _hex(String? hex) {
    if (hex == null || !hex.startsWith('#') || hex.length != 7) return null;
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }

  String _valueLabel(PriorityModel priority) {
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

  String _dateLabel(PriorityModel priority) {
    final date = priority.targetDate;
    if (date == null) return 'Sem data definida';
    final days = priority.daysUntilTarget();
    final formatted = DateFormatter.formatDate(date);
    if (days == null) return formatted;
    if (days < 0) return '$formatted (atrasado)';
    if (days == 0) return '$formatted (hoje)';
    if (days == 1) return '$formatted (amanhã)';
    return '$formatted (em $days dias)';
  }

  String _leadLabel(int minutes) {
    if (minutes == 0) return 'No dia';
    if (minutes % 10080 == 0) {
      final weeks = minutes ~/ 10080;
      return weeks == 1 ? '1 semana antes' : '$weeks semanas antes';
    }
    final days = minutes ~/ 1440;
    return days == 1 ? '1 dia antes' : '$days dias antes';
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: cs.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: context.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: context.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
