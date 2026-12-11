import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/features/financing/domain/services/debt_payoff_simulator.dart';
import 'package:bestfin/features/financing/presentation/providers/financing_provider.dart';

/// Financiamentos com saldo devedor convertidos em [PayoffDebt]. O mínimo
/// mensal é a próxima parcela em aberto; sem cronograma, cai na parcela
/// Price equivalente às parcelas restantes.
final payoffDebtsProvider = FutureProvider<List<PayoffDebt>>((ref) async {
  final financings = await ref.watch(financingsStreamProvider.future);
  final debts = <PayoffDebt>[];
  for (final f in financings) {
    if (f.outstandingBalance <= 0) continue;
    final installments = await ref.watch(
      financingInstallmentsProvider(f.id).future,
    );
    final open = installments.where((i) => i.paidDate == null).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final rate = f.interestRate / 100;
    final minPayment = open.isNotEmpty
        ? open.first.totalValue
        : pricePayment(f.outstandingBalance, rate, f.totalInstallments);
    debts.add(
      PayoffDebt(
        id: f.id,
        name: f.name,
        balance: f.outstandingBalance,
        monthlyRate: rate,
        minPayment: minPayment,
      ),
    );
  }
  return debts;
});
