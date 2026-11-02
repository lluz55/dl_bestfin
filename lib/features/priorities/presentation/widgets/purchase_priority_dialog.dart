import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/notifications/priority_reminder_provider.dart';
import 'package:bestfin/core/providers/default_account_provider.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/presentation/providers/priorities_provider.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';

enum _PurchaseAction { markOnly, markAndLaunch, cancel }

/// Mostra o fluxo de "marcar como comprado" e executa a ação escolhida.
///
/// Opção "Marcar e lançar despesa" reusa o formulário de transação existente,
/// pré-preenchido; a prioridade é marcada como comprada antes da navegação
/// (o lançamento é opcional e pode ser descartado pelo usuário).
Future<void> showPurchasePriorityDialog(
  BuildContext context,
  WidgetRef ref,
  PriorityModel priority,
) async {
  final accounts = ref.read(activeAccountsProvider);
  final defaultAccountId = ref.read(defaultAccountIdProvider);
  final accountId =
      priority.accountId ??
      (accounts.length == 1
          ? accounts.first.id
          : (defaultAccountId != null &&
                    accounts.any((a) => a.id == defaultAccountId)
                ? defaultAccountId
                : null));
  final amount = priority.estimatedMidpointInCents;
  final canLaunch = amount != null && amount > 0 && accountId != null;

  final action = await showAdaptiveDialog<_PurchaseAction>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Marcar como comprado?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(priority.name),
          if (amount != null) ...[
            const SizedBox(height: 6),
            Text('Valor estimado: ${CurrencyFormatter.formatCents(amount)}'),
          ],
          if (!canLaunch) ...[
            const SizedBox(height: 10),
            Text(
              amount == null || amount <= 0
                  ? 'Defina um valor estimado para lançar a despesa.'
                  : 'Selecione uma conta prevista para lançar a despesa.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, _PurchaseAction.cancel),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _PurchaseAction.markOnly),
          child: const Text('Só marcar'),
        ),
        if (canLaunch)
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _PurchaseAction.markAndLaunch),
            child: const Text('Marcar e lançar despesa'),
          ),
      ],
    ),
  );

  if (action == null || action == _PurchaseAction.cancel) return;

  await ref.read(markPriorityPurchasedProvider)(priority.id);
  await ref.read(priorityReminderSchedulerProvider).cancelOne(priority.id);

  if (action == _PurchaseAction.markAndLaunch && canLaunch) {
    final now = DateTime.now();
    final prefill = TransactionModel(
      id: '',
      date: now,
      description: priority.name,
      type: TransactionType.expense,
      notes: priority.notes,
      categoryId: priority.categoryIds.isNotEmpty
          ? priority.categoryIds.first
          : null,
      isCompleted: true,
      createdAt: now,
      updatedAt: now,
      entries: [
        EntryModel(
          id: '',
          transactionId: '',
          accountId: accountId,
          amount: amount,
          type: 'credit',
          createdAt: now,
        ),
      ],
    );
    if (!context.mounted) return;
    await context.push('/transaction/new', extra: prefill);
  }
}
