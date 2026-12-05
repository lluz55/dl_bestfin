import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/features/dashboard/domain/visible_recent_transactions.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_section_header.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/pending_deletion_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/delete_transaction_sheet.dart';
import 'package:bestfin/features/transactions/presentation/widgets/transaction_tile.dart';

/// Seção "Últimas transações" do dashboard: título com "Ver todas" + lista.
class DashboardRecentTransactionsSection extends StatelessWidget {
  const DashboardRecentTransactionsSection({
    super.key,
    required this.transactions,
  });

  final List<TransactionModel> transactions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardSectionHeader(
            title: 'Últimas transações',
            actionLabel: 'Ver todas',
            onAction: () => context.go('/transactions'),
            cs: context.colorScheme,
            tt: context.textTheme,
          ),
          const SizedBox(height: 8),
          _RecentTransactionsList(transactions: transactions),
        ],
      ),
    );
  }
}

/// Lista de "Últimas transações" da Home. Reaproveita o mesmo [TransactionTile]
/// da tela de Transações para manter a listagem visualmente consistente
/// (ícone de categoria, entidade, badges de pendente/agendada e ações de
/// duplicar/excluir/marcar como pago), diferindo apenas por não ter modo de
/// seleção em massa.
class _RecentTransactionsList extends ConsumerWidget {
  const _RecentTransactionsList({required this.transactions});

  final List<TransactionModel> transactions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    // Transações com exclusão pendente ("Desfazer") somem na hora.
    final transactions = visibleRecentTransactions(
      this.transactions,
      ref.watch(pendingTransactionDeletionProvider),
    );

    if (transactions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
        child: Center(
          child: Text(
            'Nenhuma transação recente encontrada.',
            style: tt.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final tx in transactions)
          TransactionTile(
            transaction: tx,
            onTap: () {
              if (Breakpoints.isCompact(context)) {
                context.push('/transaction/edit', extra: tx);
              } else {
                ref
                    .read(transactionFormModalProvider.notifier)
                    .open(transaction: tx);
              }
            },
            onClone: () {
              if (Breakpoints.isCompact(context)) {
                context.push('/transaction/new?isCloning=true', extra: tx);
              } else {
                ref
                    .read(transactionFormModalProvider.notifier)
                    .open(transaction: tx, isCloning: true);
              }
            },
            onDelete: () =>
                showDeleteTransactionSheet(context, ref, tx, allowUndo: true),
            onMarkAsPaid: tx.isPending
                ? () => ref.read(markTransactionAsPaidProvider)(tx.id)
                : null,
          ),
      ],
    );
  }
}
