import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/budgets/domain/financial_alerts.dart';
import 'package:bestfin/features/budgets/domain/models/budget_model.dart';
import 'package:bestfin/features/cashflow/domain/models/cashflow_projection.dart';

BudgetModel _budget(String id, int amount, int spent) => BudgetModel(
  id: id,
  name: 'Mercado',
  categoryIds: const [],
  categories: const [],
  year: 2026,
  month: 12,
  amount: amount,
  rolloverAmount: 0,
  spent: spent,
  createdAt: DateTime(2026, 12),
);

CashFlowProjection _projection(List<(DateTime, int)> points) =>
    CashFlowProjection(
      currentBalance: points.first.$2,
      points: [
        for (final p in points)
          CashFlowProjectionPoint(date: p.$1, cumulativeBalance: p.$2, dailyNet: 0),
      ],
      projectedBalance30d: 0,
      projectedBalance60d: 0,
      projectedBalance90d: 0,
    );

void main() {
  final now = DateTime(2026, 12, 10, 9);

  test('alerta ao atingir o limiar e ao estourar o orçamento', () {
    final alerts = evaluateFinancialAlerts(
      budgets: [
        _budget('a', 100000, 50000),
        _budget('b', 100000, 85000),
        _budget('c', 100000, 120000),
      ],
      projection: null,
      now: now,
      budgetThresholdPercent: 80,
      lowBalanceDays: 15,
    );
    expect(alerts.map((a) => a.key), [
      'budget|b|2026-12|80',
      'budget|c|2026-12|over',
    ]);
  });

  test('alerta de saldo negativo só dentro do horizonte', () {
    final projection = _projection([
      (DateTime(2026, 12, 10), 10000),
      (DateTime(2026, 12, 20), -500),
      (DateTime(2027, 1, 30), -9000),
    ]);
    final within = evaluateFinancialAlerts(
      budgets: const [],
      projection: projection,
      now: now,
      budgetThresholdPercent: 0,
      lowBalanceDays: 15,
    );
    expect(within.single.key, 'lowbal|2026-12-20');
    expect(within.single.body, contains('10 dias'));

    final tooShort = evaluateFinancialAlerts(
      budgets: const [],
      projection: projection,
      now: now,
      budgetThresholdPercent: 0,
      lowBalanceDays: 7,
    );
    expect(tooShort, isEmpty);
  });

  test('limiares em zero desligam os alertas', () {
    expect(
      evaluateFinancialAlerts(
        budgets: [_budget('c', 100, 500)],
        projection: _projection([(DateTime(2026, 12, 10), -1)]),
        now: now,
        budgetThresholdPercent: 0,
        lowBalanceDays: 0,
      ),
      isEmpty,
    );
  });
}
