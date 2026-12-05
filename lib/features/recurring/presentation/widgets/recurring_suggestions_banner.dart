import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/features/recurring/domain/models/recurring_rule.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_suggestions_provider.dart';
import 'package:bestfin/features/recurring/presentation/widgets/recurring_suggestions_sheet.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';

/// Aviso dispensável de recorrências descobertas no histórico.
///
/// Só aparece quando há sugestões (confiança ≥ 0,70 e nenhuma dispensada).
/// Tocar abre [RecurringSuggestionsSheet]; fechar esconde o aviso nesta visita
/// sem dispensar as sugestões (a dispensa definitiva é por item).
class RecurringSuggestionsBanner extends ConsumerStatefulWidget {
  const RecurringSuggestionsBanner({super.key});

  @override
  ConsumerState<RecurringSuggestionsBanner> createState() =>
      _RecurringSuggestionsBannerState();
}

class _RecurringSuggestionsBannerState
    extends ConsumerState<RecurringSuggestionsBanner> {
  bool _dismissed = false;

  Future<void> _openSuggestions() async {
    final suggestion = await showAdaptiveModal<RecurringSuggestion>(
      context: context,
      maxHeightFraction: 0.8,
      builder: (_) => const RecurringSuggestionsSheet(),
    );
    if (suggestion == null || !mounted) return;

    // Nada é criado aqui: abre o formulário de lançamento já preenchido, com o
    // assistente de recorrência em primeiro plano. A regra só nasce quando o
    // usuário confirma no formulário.
    ref
        .read(transactionFormModalProvider.notifier)
        .open(
          type: suggestion.type,
          draft: recurringDraftFromSuggestion(suggestion),
          openRecurringWizard: true,
        );
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final cs = context.colorScheme;
    final tt = context.textTheme;
    final count = ref.watch(recurringSuggestionsProvider).value?.length ?? 0;
    if (count == 0) return const SizedBox.shrink();

    final plural = count == 1 ? 'lançamento' : 'lançamentos';
    final verb = count == 1 ? 'parece recorrente' : 'parecem recorrentes';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        color: cs.tertiaryContainer,
        child: ListTile(
          onTap: _openSuggestions,
          leading: Icon(
            Icons.auto_awesome_rounded,
            color: cs.onTertiaryContainer,
          ),
          title: Text(
            'Encontrei $count $plural que $verb',
            style: tt.titleSmall?.copyWith(
              color: cs.onTertiaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            'Toque para revisar e transformar em regra.',
            style: tt.bodySmall?.copyWith(color: cs.onTertiaryContainer),
          ),
          trailing: IconButton(
            icon: Icon(Icons.close_rounded, color: cs.onTertiaryContainer),
            tooltip: 'Dispensar aviso',
            onPressed: () => setState(() => _dismissed = true),
          ),
        ),
      ),
    );
  }
}

/// Rascunho do formulário de lançamento preenchido com a sugestão.
///
/// A periodicidade descoberta é convertida para a frequência da regra; as que
/// não têm enum próprio (bimestral/trimestral) viram `monthly` com `interval`
/// 2/3, a mesma representação aceita pelo repositório de recorrências.
TransactionDraft recurringDraftFromSuggestion(RecurringSuggestion suggestion) {
  return TransactionDraft(
    type: suggestion.type,
    amountInCents: suggestion.suggestedAmountInCents,
    description: suggestion.description,
    accountId: suggestion.accountId,
    categoryId: suggestion.categoryId,
    recurringFrequency: _frequencyFor(suggestion.periodicity),
    recurringInterval: _intervalFor(suggestion.periodicity),
    recurringStartDate: suggestion.nextDate,
  );
}

RecurringFrequency _frequencyFor(RecurringPeriodicity periodicity) {
  return switch (periodicity) {
    RecurringPeriodicity.weekly => RecurringFrequency.weekly,
    RecurringPeriodicity.biweekly => RecurringFrequency.biweekly,
    RecurringPeriodicity.monthly => RecurringFrequency.monthly,
    RecurringPeriodicity.bimonthly => RecurringFrequency.monthly,
    RecurringPeriodicity.quarterly => RecurringFrequency.monthly,
    RecurringPeriodicity.yearly => RecurringFrequency.yearly,
  };
}

int _intervalFor(RecurringPeriodicity periodicity) {
  return switch (periodicity) {
    RecurringPeriodicity.bimonthly => 2,
    RecurringPeriodicity.quarterly => 3,
    _ => 1,
  };
}
