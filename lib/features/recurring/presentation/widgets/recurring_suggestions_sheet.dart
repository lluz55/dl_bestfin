import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/amount_display.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_suggestions_provider.dart';

/// Lista de recorrências descobertas no histórico.
///
/// Cada item pode ser **transformado em regra** (fecha a lista e devolve a
/// sugestão para quem abriu, que exibe o formulário já preenchido) ou
/// **dispensado** (definitivo, persistido em `SharedPreferences`). Nada é
/// criado, alterado ou apagado aqui.
class RecurringSuggestionsSheet extends ConsumerWidget {
  const RecurringSuggestionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final asyncSuggestions = ref.watch(recurringSuggestionsProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sugestões de recorrência',
            style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Encontramos lançamentos com o mesmo padrão. Transforme em regra '
            'quando fizer sentido — nada é criado sem a sua confirmação.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Flexible(
            child: asyncSuggestions.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: AppLoadingIndicator(),
                ),
              ),
              error: (e, stackTrace) => AppErrorState.compact(
                error: e,
                stackTrace: stackTrace,
                title: 'Não foi possível analisar o histórico agora.',
                onRetry: () => ref.invalidate(recurringSuggestionsProvider),
              ),
              data: (suggestions) => suggestions.isEmpty
                  ? const _EmptySuggestions()
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: suggestions.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) =>
                          _SuggestionTile(suggestion: suggestions[index]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestionTile extends ConsumerWidget {
  const _SuggestionTile({required this.suggestion});

  final RecurringSuggestion suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final isExpense = suggestion.type == TransactionType.expense;
    final dateFormat = DateFormat('dd/MM/yyyy');
    final description = suggestion.description.trim().isEmpty
        ? 'Sem descrição'
        : suggestion.description.trim();

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    description,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                AmountDisplay(
                  amountInCents: isExpense
                      ? -suggestion.suggestedAmountInCents
                      : suggestion.suggestedAmountInCents,
                  style: tt.titleSmall,
                  showSign: false,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${suggestion.periodicity.label} · próxima em '
              '${dateFormat.format(suggestion.nextDate)} · '
              '${suggestion.occurrenceCount} ocorrências',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (!suggestion.isFixedAmount) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: cs.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Valor variável — sugerimos a mediana.',
                      style: tt.bodySmall?.copyWith(color: cs.tertiary),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Transformar em regra',
                    icon: Icons.repeat_rounded,
                    size: AppButtonSize.compact,
                    expanded: true,
                    onPressed: () => Navigator.of(context).pop(suggestion),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => _dismiss(context, ref),
                  child: const Text('Dispensar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _dismiss(BuildContext context, WidgetRef ref) async {
    // Captura o messenger antes do await: o botão pode sair da árvore quando a
    // sugestão some da lista.
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(recurringSuggestionsProvider.notifier).dismiss(suggestion);
    messenger.showSnackBar(
      const SnackBar(content: Text('Sugestão dispensada.')),
    );
  }
}

class _EmptySuggestions extends StatelessWidget {
  const _EmptySuggestions();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 40,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'Nenhuma sugestão pendente.',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
