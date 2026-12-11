import 'package:flutter/material.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_cards_provider.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_card_form_modal_provider.dart';
import 'package:bestfin/features/credit_cards/presentation/widgets/credit_card_visual_widget.dart';
import 'package:bestfin/features/credit_cards/presentation/widgets/limit_bar_widget.dart';
import 'package:bestfin/features/credit_cards/presentation/widgets/invoice_timeline_widget.dart';
import 'package:go_router/go_router.dart';

class CreditCardDetailScreen extends ConsumerWidget {
  final String cardId;

  const CreditCardDetailScreen({super.key, required this.cardId});

  Future<void> _deleteCard(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir Cartão'),
        content: const Text(
          'Tem certeza que deseja excluir este cartão? Todas as faturas associadas serão apagadas, e a conta vinculada será arquivada.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('CANCELAR'),
          ),
          AppButton(
            label: 'EXCLUIR',
            variant: AppButtonVariant.text,
            size: AppButtonSize.compact,
            color: context.colorScheme.error,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(creditCardRepositoryProvider).deleteCreditCard(cardId);
        if (context.mounted) {
          context.pop();
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Erro ao excluir cartão: $e')));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    ref.watch(valuesHiddenProvider);
    final cardAsync = ref.watch(creditCardByIdStreamProvider(cardId));
    final invoicesAsync = ref.watch(invoicesStreamProvider(cardId));

    return cardAsync.when(
      data: (card) => Scaffold(
        backgroundColor: cs.surface,
        appBar: AppPageAppBar(
          title: card.name,
          showVisibilityToggle: true,
          infoDescription: 'Acompanhe o resumo completo do cartão de crédito: limite, fatura atual, próximas faturas e histórico completo.',
          infoFeatures: [
            'Limite disponível e utilizado',
            'Fatura atual com detalhamento',
            'Linha do tempo de faturas',
            'Editar ou excluir cartão',
          ],
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => ref
                  .read(creditCardFormModalProvider.notifier)
                  .open(card: card),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _deleteCard(context, ref),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CreditCardVisualWidget(card: card),
              const SizedBox(height: 16),
              LimitBarWidget(card: card),
              const SizedBox(height: 32),
              Text(
                'HISTÓRICO DE FATURAS',
                style: tt.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              invoicesAsync.when(
                data: (invoices) =>
                    InvoiceTimelineWidget(invoices: invoices, cardId: cardId),
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: AppLoadingIndicator(),
                  ),
                ),
                error: (err, stack) => AppErrorState.compact(
                  error: err,
                  stackTrace: stack,
                  title: 'Não foi possível carregar as faturas.',
                  onRetry: () => ref.invalidate(invoicesStreamProvider(cardId)),
                ),
              ),
              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
      loading: () => Scaffold(
        backgroundColor: cs.surface,
        appBar: const AppPageAppBar(title: ''),
        body: const Center(child: AppLoadingIndicator()),
      ),
      error: (err, stack) => Scaffold(
        backgroundColor: cs.surface,
        appBar: const AppPageAppBar(title: ''),
        body: AppErrorState(
          error: err,
          stackTrace: stack,
          onRetry: () => ref.invalidate(creditCardByIdStreamProvider(cardId)),
        ),
      ),
    );
  }
}
