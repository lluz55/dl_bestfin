import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/financing/domain/services/debt_payoff_simulator.dart';
import 'package:bestfin/features/financing/presentation/providers/debt_payoff_provider.dart';

/// Simulador de quitação: compara avalanche × bola de neve com um aporte
/// extra mensal sobre todos os financiamentos em aberto.
class DebtPayoffScreen extends ConsumerStatefulWidget {
  const DebtPayoffScreen({super.key});

  @override
  ConsumerState<DebtPayoffScreen> createState() => _DebtPayoffScreenState();
}

class _DebtPayoffScreenState extends ConsumerState<DebtPayoffScreen> {
  final _extraController = TextEditingController();
  int _extraCents = 0;
  PayoffStrategy _strategy = PayoffStrategy.avalanche;

  @override
  void dispose() {
    _extraController.dispose();
    super.dispose();
  }

  void _onExtraChanged(String value) {
    // Entrada estilo caixa registradora: os dígitos digitados são centavos.
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    final cents = digits.isEmpty ? 0 : int.parse(digits);
    final text = CurrencyFormatter.centsToInputString(cents);
    _extraController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _extraCents = cents);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(valuesHiddenProvider);
    final debtsAsync = ref.watch(payoffDebtsProvider);
    return Scaffold(
      appBar: const AppPageAppBar(
        title: 'Plano de quitação',
        showVisibilityToggle: true,
        infoDescription:
            'Simule a quitação dos seus financiamentos com um valor extra por mês e compare as estratégias avalanche (maior juro primeiro) e bola de neve (menor saldo primeiro).',
        infoFeatures: [
          'Comparação avalanche × bola de neve',
          'Economia de juros e meses com aporte extra',
          'Ordem e mês de quitação de cada dívida',
        ],
      ),
      body: debtsAsync.when(
        loading: () => const Center(child: AppLoadingIndicator()),
        error: (e, stack) => AppErrorState(
          error: e,
          stackTrace: stack,
          onRetry: () => ref.invalidate(payoffDebtsProvider),
        ),
        data: (debts) {
          if (debts.isEmpty) {
            return const EmptyState(
              icon: Icons.celebration_outlined,
              title: 'Nenhuma dívida em aberto',
              description:
                  'Cadastre um financiamento para simular a quitação.',
            );
          }
          return _buildBody(context, debts);
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, List<PayoffDebt> debts) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final baseline = simulateDebtPayoff(debts, strategy: _strategy);
    final avalanche = simulateDebtPayoff(
      debts,
      strategy: PayoffStrategy.avalanche,
      extraMonthly: _extraCents,
    );
    final snowball = simulateDebtPayoff(
      debts,
      strategy: PayoffStrategy.snowball,
      extraMonthly: _extraCents,
    );
    final chosen = _strategy == PayoffStrategy.avalanche ? avalanche : snowball;
    final savedInterest = baseline.totalInterest - chosen.totalInterest;
    final savedMonths = baseline.months - chosen.months;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _extraController,
          keyboardType: TextInputType.number,
          onChanged: _onExtraChanged,
          decoration: const InputDecoration(
            labelText: 'Valor extra por mês',
            prefixText: 'R\$ ',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        SegmentedButton<PayoffStrategy>(
          segments: const [
            ButtonSegment(
              value: PayoffStrategy.avalanche,
              label: Text('Avalanche'),
              icon: Icon(Icons.trending_down_rounded),
            ),
            ButtonSegment(
              value: PayoffStrategy.snowball,
              label: Text('Bola de neve'),
              icon: Icon(Icons.ac_unit_rounded),
            ),
          ],
          selected: {_strategy},
          onSelectionChanged: (s) => setState(() => _strategy = s.first),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chosen.completed
                      ? 'Quitado em ${_months(chosen.months)}'
                      : 'O valor mensal não cobre os juros',
                  style: tt.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'Juros totais: ${CurrencyFormatter.formatCents(chosen.totalInterest)}',
                  style: tt.bodyMedium,
                ),
                if (_extraCents > 0 && chosen.completed) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Economia: ${CurrencyFormatter.formatCents(savedInterest)} em juros e ${_months(savedMonths)} a menos',
                    style: tt.bodyMedium?.copyWith(color: cs.primary),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _ComparisonRow(avalanche: avalanche, snowball: snowball),
        const SizedBox(height: 16),
        Text('Ordem de quitação', style: tt.titleMedium),
        const SizedBox(height: 8),
        for (final (i, m) in chosen.milestones.indexed)
          ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Text(m.name),
            subtitle: Text(
              'Juros pagos: ${CurrencyFormatter.formatCents(m.interestPaid)}',
            ),
            trailing: Text('mês ${m.month}', style: tt.labelLarge),
          ),
      ],
    );
  }
}

String _months(int m) {
  final y = m ~/ 12;
  final r = m % 12;
  if (y == 0) return '$r ${r == 1 ? 'mês' : 'meses'}';
  final years = '$y ${y == 1 ? 'ano' : 'anos'}';
  return r == 0 ? years : '$years e $r ${r == 1 ? 'mês' : 'meses'}';
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({required this.avalanche, required this.snowball});

  final PayoffResult avalanche;
  final PayoffResult snowball;

  @override
  Widget build(BuildContext context) {
    final tt = context.textTheme;
    Widget cell(String label, PayoffResult r) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: tt.labelLarge),
              const SizedBox(height: 4),
              Text(r.completed ? _months(r.months) : '—', style: tt.titleMedium),
              Text(
                CurrencyFormatter.formatCents(r.totalInterest),
                style: tt.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        cell('Avalanche', avalanche),
        const SizedBox(width: 8),
        cell('Bola de neve', snowball),
      ],
    );
  }
}
