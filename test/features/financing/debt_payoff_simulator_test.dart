import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/financing/domain/services/debt_payoff_simulator.dart';

void main() {
  const cheapBig = PayoffDebt(
    id: 'a',
    name: 'Carro',
    balance: 2000000,
    monthlyRate: 0.01,
    minPayment: 50000,
  );
  const expensiveSmall = PayoffDebt(
    id: 'b',
    name: 'Empréstimo',
    balance: 300000,
    monthlyRate: 0.05,
    minPayment: 20000,
  );

  test('avalanche paga menos juros que bola de neve', () {
    final debts = [cheapBig, expensiveSmall];
    final av = simulateDebtPayoff(
      debts,
      strategy: PayoffStrategy.avalanche,
      extraMonthly: 30000,
    );
    final sb = simulateDebtPayoff(
      debts,
      strategy: PayoffStrategy.snowball,
      extraMonthly: 30000,
    );
    expect(av.completed, isTrue);
    expect(sb.completed, isTrue);
    expect(av.totalInterest, lessThanOrEqualTo(sb.totalInterest));
    expect(av.milestones.first.debtId, 'b');
  });

  test('aporte extra reduz meses e juros', () {
    final base = simulateDebtPayoff(
      [cheapBig],
      strategy: PayoffStrategy.avalanche,
    );
    final extra = simulateDebtPayoff(
      [cheapBig],
      strategy: PayoffStrategy.avalanche,
      extraMonthly: 50000,
    );
    expect(extra.months, lessThan(base.months));
    expect(extra.totalInterest, lessThan(base.totalInterest));
    expect(base.totalPaid, 2000000 + base.totalInterest);
  });

  test('orçamento abaixo dos juros não converge', () {
    final r = simulateDebtPayoff(
      [
        const PayoffDebt(
          id: 'x',
          name: 'X',
          balance: 1000000,
          monthlyRate: 0.1,
          minPayment: 1000,
        ),
      ],
      strategy: PayoffStrategy.snowball,
      maxMonths: 24,
    );
    expect(r.completed, isFalse);
    expect(r.months, 24);
  });

  test('pricePayment bate com a fórmula Price', () {
    expect(pricePayment(100000, 0, 10), 10000);
    expect(pricePayment(100000, 0.01, 12), 8885);
  });
}
