import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/cashflow/domain/financial_calendar.dart';
import 'package:bestfin/features/cashflow/presentation/providers/financial_calendar_provider.dart';

/// Calendário mensal com transações (realizadas e pendentes) e vencimentos
/// de faturas de cartão.
class FinancialCalendarScreen extends ConsumerStatefulWidget {
  const FinancialCalendarScreen({super.key});

  @override
  ConsumerState<FinancialCalendarScreen> createState() =>
      _FinancialCalendarScreenState();
}

class _FinancialCalendarScreenState
    extends ConsumerState<FinancialCalendarScreen> {
  static final _monthFormat = DateFormat('MMMM y', 'pt_BR');
  static const _weekdays = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];

  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selected = _month;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(valuesHiddenProvider);
    final tt = context.textTheme;
    final daysAsync = ref.watch(financialCalendarProvider(_month));

    return Scaffold(
      appBar: const AppPageAppBar(
        title: 'Calendário',
        showVisibilityToggle: true,
        infoDescription:
            'Veja dia a dia o que entrou, o que saiu e o que ainda vai vencer: transações pendentes, recorrências e faturas de cartão.',
        infoFeatures: [
          'Entradas e saídas por dia',
          'Pendências destacadas',
          'Vencimentos de faturas',
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded),
                  tooltip: 'Mês anterior',
                  onPressed: () => _shiftMonth(-1),
                ),
                Expanded(
                  child: Text(
                    toBeginningOfSentenceCase(_monthFormat.format(_month)),
                    textAlign: TextAlign.center,
                    style: tt.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded),
                  tooltip: 'Próximo mês',
                  onPressed: () => _shiftMonth(1),
                ),
              ],
            ),
          ),
          Expanded(
            child: daysAsync.when(
              loading: () => const Center(child: AppLoadingIndicator()),
              error: (e, stack) => AppErrorState(
                error: e,
                stackTrace: stack,
                onRetry: () =>
                    ref.invalidate(financialCalendarProvider(_month)),
              ),
              data: (days) => _buildContent(context, days),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, Map<DateTime, CalendarDay> days) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final firstWeekday = _month.weekday % 7; // domingo = 0
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final today = DateTime.now();
    final selectedDay = days[_selected];

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        Row(
          children: [
            for (final w in _weekdays)
              Expanded(
                child: Center(
                  child: Text(w, style: tt.labelMedium),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 0.85,
          ),
          itemCount: firstWeekday + daysInMonth,
          itemBuilder: (context, index) {
            if (index < firstWeekday) return const SizedBox.shrink();
            final date = DateTime(
              _month.year,
              _month.month,
              index - firstWeekday + 1,
            );
            final day = days[date];
            final isToday = date.year == today.year &&
                date.month == today.month &&
                date.day == today.day;
            return _DayCell(
              date: date,
              day: day,
              isToday: isToday,
              isSelected: date == _selected,
              onTap: () => setState(() => _selected = date),
            );
          },
        ),
        const Divider(height: 24),
        Text(
          DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(_selected),
          style: tt.titleMedium,
        ),
        const SizedBox(height: 8),
        if (selectedDay == null || selectedDay.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nada neste dia.',
              textAlign: TextAlign.center,
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else ...[
          for (final inv in selectedDay.invoices)
            ListTile(
              leading: Icon(Icons.credit_card_rounded, color: cs.tertiary),
              title: Text('Vencimento da fatura — ${inv.cardName}'),
              onTap: () => context.push(
                '/credit-cards/${inv.cardId}/invoices/${inv.invoiceId}',
              ),
            ),
          for (final t in selectedDay.transactions)
            ListTile(
              leading: Icon(
                t.isCompleted
                    ? Icons.check_circle_outline_rounded
                    : Icons.schedule_rounded,
                color: t.isCompleted ? cs.onSurfaceVariant : cs.secondary,
              ),
              title: Text(t.description),
              subtitle: t.isCompleted ? null : const Text('Pendente'),
              trailing: Text(
                CurrencyFormatter.formatCents(
                  t.type == TransactionType.expense ? -t.amount : t.amount,
                ),
                style: tt.labelLarge?.copyWith(
                  color: t.type == TransactionType.income
                      ? cs.primary
                      : t.type == TransactionType.expense
                      ? cs.error
                      : cs.onSurface,
                ),
              ),
              onTap: () => context.push('/transaction/edit', extra: t),
            ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.day,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime date;
  final CalendarDay? day;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final d = day;
    final dots = <Color>[
      if (d != null && d.income > 0) cs.primary,
      if (d != null && d.expense > 0) cs.error,
      if (d != null && d.invoices.isNotEmpty) cs.tertiary,
    ];
    return Semantics(
      button: true,
      selected: isSelected,
      label: _semanticLabel(d),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isSelected ? cs.primaryContainer : null,
            borderRadius: BorderRadius.circular(12),
            border: isToday ? Border.all(color: cs.primary) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: tt.bodyMedium?.copyWith(
                  fontWeight: d != null && d.hasPending
                      ? FontWeight.bold
                      : null,
                  color: isSelected ? cs.onPrimaryContainer : null,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final c in dots)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _semanticLabel(CalendarDay? d) {
    final parts = ['Dia ${date.day}'];
    if (d != null) {
      if (d.income > 0) parts.add('entradas');
      if (d.expense > 0) parts.add('saídas');
      if (d.invoices.isNotEmpty) parts.add('vencimento de fatura');
      if (d.hasPending) parts.add('com pendências');
    }
    return parts.join(', ');
  }
}
