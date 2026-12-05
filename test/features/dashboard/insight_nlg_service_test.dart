import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/dashboard/domain/detect_spending_anomalies.dart';
import 'package:bestfin/features/dashboard/domain/insight_nlg_service.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime(2026, 6, 15);

SpendingAnomaly _anomaly({
  required int current,
  required int reference,
  String? categoryId = 'cat-food',
  String categoryName = 'Alimentação',
  String? transactionId,
}) {
  return SpendingAnomaly(
    kind: transactionId == null
        ? SpendingAnomalyKind.categoryAbovePattern
        : SpendingAnomalyKind.isolatedTransaction,
    categoryId: categoryId,
    categoryName: categoryName,
    currentAmountInCents: current,
    referenceAmountInCents: reference,
    variationInCents: current - reference,
    variationPercent: (current - reference) / reference,
    transactionId: transactionId,
  );
}

RecurringSuggestion _recurrence({
  String key = 'expense|desc:netflix|monthly',
  String description = 'Netflix',
  int amount = 4990,
  double confidence = 0.9,
}) {
  return RecurringSuggestion(
    key: key,
    description: description,
    type: TransactionType.expense,
    periodicity: RecurringPeriodicity.monthly,
    suggestedAmountInCents: amount,
    nextDate: DateTime(2026, 7, 5),
    confidence: confidence,
    isFixedAmount: true,
    occurrenceCount: 6,
  );
}

InsightBudgetStatus _budget({
  String id = 'budget-1',
  String name = 'Mercado',
  int spent = 85000,
  int limit = 100000,
}) {
  return InsightBudgetStatus(
    budgetId: id,
    name: name,
    spentInCents: spent,
    limitInCents: limit,
  );
}

InsightPeriodSummary _summary({
  int income = 500000,
  int expense = 300000,
  int balance = 200000,
  double? change = 0.1,
}) {
  return InsightPeriodSummary(
    incomeInCents: income,
    expenseInCents: expense,
    balanceInCents: balance,
    expenseChangePercent: change,
  );
}

void main() {
  setUp(() => CurrencyFormatter.valuesHidden = false);
  tearDown(() => CurrencyFormatter.valuesHidden = false);

  const service = InsightNlgService();

  group('InsightNlgService.generate', () {
    test(
      'prioriza anomalia > orçamento > recorrência > resumo e limita a 3',
      () {
        final result = service.generate(
          InsightNlgInput(
            now: _now,
            summary: _summary(),
            topCategories: const [
              InsightTopCategory(
                categoryId: 'cat-food',
                categoryName: 'Alimentação',
                amountInCents: 80000,
              ),
            ],
            anomalies: [
              _anomaly(current: 60000, reference: 10000),
              _anomaly(
                current: 100000,
                reference: 10000,
                transactionId: 'tx-outlier',
              ),
            ],
            budgets: [
              _budget(),
              // Abaixo do limiar de "perto do limite": não deve aparecer.
              _budget(
                id: 'budget-low',
                name: 'Lazer',
                spent: 5000,
                limit: 100000,
              ),
            ],
            pendingRecurrences: [_recurrence()],
          ),
        );

        expect(result, hasLength(3));
        expect(result.map((i) => i.kind), [
          DashboardInsightKind.anomaly,
          DashboardInsightKind.anomaly,
          DashboardInsightKind.budget,
        ]);
        expect(result.last.route.type, InsightRouteType.budget);
        expect(result.last.route.targetId, 'budget-1');
        expect(
          result.any((i) => i.kind == DashboardInsightKind.summary),
          isFalse,
        );
      },
    );

    test('texto é determinístico para a mesma entrada', () {
      final input = InsightNlgInput(
        now: _now,
        summary: _summary(),
        topCategories: const [
          InsightTopCategory(
            categoryId: 'cat-food',
            categoryName: 'Alimentação',
            amountInCents: 80000,
            changePercent: 0.15,
          ),
        ],
        anomalies: [_anomaly(current: 60000, reference: 10000)],
        budgets: [_budget()],
        pendingRecurrences: [_recurrence()],
      );

      final first = service.generate(input);
      final second = service.generate(input);

      expect(first, second);
      expect(first.first.text, contains('Alimentação'));
    });

    test('modo privacidade oculta todos os valores monetários', () {
      final result = service.generate(
        InsightNlgInput(
          now: _now,
          privacyMode: true,
          summary: _summary(),
          topCategories: const [
            InsightTopCategory(
              categoryId: 'cat-food',
              categoryName: 'Alimentação',
              amountInCents: 80000,
            ),
          ],
          anomalies: [_anomaly(current: 60000, reference: 10000)],
          budgets: [_budget()],
          pendingRecurrences: [_recurrence()],
        ),
      );

      expect(result, isNotEmpty);
      for (final insight in result) {
        expect(insight.text, contains('•••••'));
        expect(insight.text, isNot(contains('1.000,00')));
        expect(insight.text, isNot(contains('600,00')));
      }
    });

    test('lista vazia quando não há primitivos suficientes', () {
      final result = service.generate(InsightNlgInput(now: _now));

      expect(result, isEmpty);
    });

    test('resumo usa a maior categoria e leva rota de categoria', () {
      final result = service.generate(
        InsightNlgInput(
          now: _now,
          summary: _summary(balance: -10000, change: -0.2),
          topCategories: const [
            InsightTopCategory(
              categoryId: 'cat-leisure',
              categoryName: 'Lazer',
              amountInCents: 30000,
            ),
          ],
        ),
      );

      expect(result, hasLength(1));
      final insight = result.single;
      expect(insight.kind, DashboardInsightKind.summary);
      expect(insight.severity, InsightSeverity.warning);
      expect(insight.text, contains('Lazer'));
      expect(insight.text, contains('caíram'));
      expect(insight.route.type, InsightRouteType.category);
      expect(insight.route.targetId, 'cat-leisure');
    });

    test('recorrência aponta para a lista de recorrências', () {
      final result = service.generate(
        InsightNlgInput(now: _now, pendingRecurrences: [_recurrence()]),
      );

      expect(result, hasLength(1));
      expect(result.single.kind, DashboardInsightKind.recurrence);
      expect(result.single.route.type, InsightRouteType.recurringList);
      expect(result.single.text, contains('Netflix'));
    });
  });
}
