import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/dashboard/domain/detect_spending_anomalies.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime(2026, 6, 15);

TransactionModel _tx({
  required String id,
  required DateTime date,
  required int amount,
  String description = 'Supermercado',
  TransactionType type = TransactionType.expense,
  String? categoryId = 'cat-food',
  String? entityId,
  String? recurringRuleId,
  String? installmentPlanId,
  bool isCompleted = true,
  bool isConfirmed = true,
}) {
  return TransactionModel(
    id: id,
    date: date,
    description: description,
    type: type,
    categoryId: categoryId,
    entityId: entityId,
    recurringRuleId: recurringRuleId,
    installmentPlanId: installmentPlanId,
    isCompleted: isCompleted,
    isConfirmed: isConfirmed,
    createdAt: date,
    updatedAt: date,
    entries: [
      EntryModel(
        id: '$id-entry',
        transactionId: id,
        accountId: 'acc-1',
        amount: amount,
        type: 'debit',
        createdAt: date,
      ),
    ],
  );
}

/// Histórico de janeiro a maio com [amount] por mês, sempre no dia 10.
List<TransactionModel> _baselineMonths({
  int amount = 10000,
  String categoryId = 'cat-food',
}) {
  return [
    for (var month = 1; month <= 5; month++)
      _tx(
        id: 'base-$month',
        date: DateTime(2026, month, 10),
        amount: amount,
        categoryId: categoryId,
      ),
  ];
}

void main() {
  group('detectSpendingAnomalies — categoria acima do padrão', () {
    test('categoria muito acima da mediana gera anomalia tipada', () {
      final anomalies = detectSpendingAnomalies([
        ..._baselineMonths(),
        _tx(id: 'current', date: DateTime(2026, 6, 10), amount: 60000),
      ], _now);

      expect(anomalies, hasLength(1));
      final anomaly = anomalies.single;
      expect(anomaly.kind, SpendingAnomalyKind.categoryAbovePattern);
      expect(anomaly.categoryId, 'cat-food');
      expect(anomaly.categoryName, 'Sem categoria');
      expect(anomaly.currentAmountInCents, 60000);
      expect(anomaly.referenceAmountInCents, 10000);
      expect(anomaly.variationInCents, 50000);
      expect(anomaly.variationPercent, closeTo(5.0, 1e-9));
      expect(anomaly.transactionId, isNull);
    });

    test(
      'histórico insuficiente (menos de 3 meses com movimento) silencia',
      () {
        final anomalies = detectSpendingAnomalies([
          _tx(id: 'apr', date: DateTime(2026, 4, 10), amount: 10000),
          _tx(id: 'may', date: DateTime(2026, 5, 10), amount: 10000),
          _tx(id: 'current', date: DateTime(2026, 6, 10), amount: 60000),
        ], _now);

        expect(anomalies, isEmpty);
      },
    );

    test('variação pequena em reais não alerta mesmo com percentual alto', () {
      final anomalies = detectSpendingAnomalies([
        ..._baselineMonths(),
        // +40% (acima dos 30%), mas só R$ 40,00 (abaixo dos R$ 50,00).
        _tx(id: 'current', date: DateTime(2026, 6, 10), amount: 14000),
      ], _now);

      expect(anomalies, isEmpty);
    });

    test('mediana e MAD ignoram meses sem movimento na categoria', () {
      final anomalies = detectSpendingAnomalies([
        // Apenas 3 meses com movimento, todos em R$ 100,00.
        _tx(id: 'mar', date: DateTime(2026, 3, 10), amount: 10000),
        _tx(id: 'apr', date: DateTime(2026, 4, 10), amount: 10000),
        _tx(id: 'may', date: DateTime(2026, 5, 10), amount: 10000),
        _tx(id: 'current', date: DateTime(2026, 6, 10), amount: 20000),
      ], _now);

      expect(anomalies, hasLength(1));
      expect(anomalies.single.referenceAmountInCents, 10000);
    });

    test('considera só os lançamentos até o mesmo dia do mês', () {
      final anomalies = detectSpendingAnomalies([
        ..._baselineMonths(),
        // Dia 10: entra no total atual.
        _tx(id: 'current-in', date: DateTime(2026, 6, 10), amount: 20000),
        // Dia 20 (depois de `now`): não pode inflar o mês corrente.
        _tx(id: 'current-future', date: DateTime(2026, 6, 20), amount: 90000),
      ], _now);

      expect(anomalies, hasLength(1));
      expect(anomalies.single.currentAmountInCents, 20000);
    });
  });

  group('detectSpendingAnomalies — lançamento isolado', () {
    test('lançamento muito acima do padrão da categoria é sinalizado', () {
      final history = [
        for (var day = 1; day <= 12; day++)
          _tx(id: 'normal-$day', date: DateTime(2026, 5, day), amount: 10000),
        _tx(id: 'outlier', date: DateTime(2026, 6, 12), amount: 100000),
      ];

      final anomalies = detectSpendingAnomalies(history, _now);
      final isolated = anomalies
          .where((a) => a.kind == SpendingAnomalyKind.isolatedTransaction)
          .toList();

      expect(isolated, hasLength(1));
      final anomaly = isolated.single;
      expect(anomaly.transactionId, 'outlier');
      expect(anomaly.categoryId, 'cat-food');
      expect(anomaly.currentAmountInCents, 100000);
      expect(anomaly.referenceAmountInCents, 10000);
      expect(anomaly.variationInCents, 90000);
      expect(anomaly.variationPercent, closeTo(9.0, 1e-9));
    });

    test('categoria com menos de 10 lançamentos não avalia isolado', () {
      final history = [
        for (var day = 1; day <= 8; day++)
          _tx(id: 'normal-$day', date: DateTime(2026, 5, day), amount: 10000),
        _tx(id: 'outlier', date: DateTime(2026, 6, 12), amount: 100000),
      ];

      final anomalies = detectSpendingAnomalies(history, _now);

      expect(
        anomalies.where(
          (a) => a.kind == SpendingAnomalyKind.isolatedTransaction,
        ),
        isEmpty,
      );
    });

    test('não considera lançamentos fora da janela de 180 dias', () {
      final history = [
        // Fora da janela: não conta para o mínimo de 10.
        for (var day = 1; day <= 9; day++)
          _tx(id: 'old-$day', date: DateTime(2025, 11, day), amount: 10000),
        _tx(id: 'recent', date: DateTime(2026, 5, 1), amount: 10000),
        _tx(id: 'outlier', date: DateTime(2026, 6, 12), amount: 100000),
      ];

      final anomalies = detectSpendingAnomalies(history, _now);

      expect(
        anomalies.where(
          (a) => a.kind == SpendingAnomalyKind.isolatedTransaction,
        ),
        isEmpty,
      );
    });
  });

  group('detectSpendingAnomalies — exclusões', () {
    test('transferências, parcelas, recorrências e não confirmadas ficam de '
        'fora', () {
      final anomalies = detectSpendingAnomalies([
        ..._baselineMonths(),
        _tx(id: 'current', date: DateTime(2026, 6, 10), amount: 60000),
        _tx(
          id: 'transfer',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          type: TransactionType.transfer,
        ),
        _tx(
          id: 'installment',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          installmentPlanId: 'plan-1',
        ),
        _tx(
          id: 'recurring',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          recurringRuleId: 'rule-1',
        ),
        _tx(
          id: 'not-completed',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          isCompleted: false,
        ),
        _tx(
          id: 'not-confirmed',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          isConfirmed: false,
        ),
        _tx(
          id: 'income',
          date: DateTime(2026, 6, 11),
          amount: 900000,
          type: TransactionType.income,
        ),
      ], _now);

      expect(anomalies, hasLength(1));
      expect(anomalies.single.currentAmountInCents, 60000);
      expect(anomalies.single.transactionId, isNull);
    });

    test('lançamentos excluídos não entram na estatística de isolado', () {
      final anomalies = detectSpendingAnomalies([
        for (var day = 1; day <= 12; day++)
          _tx(id: 'normal-$day', date: DateTime(2026, 5, day), amount: 10000),
        _tx(
          id: 'transfer',
          date: DateTime(2026, 6, 12),
          amount: 900000,
          type: TransactionType.transfer,
        ),
        _tx(
          id: 'installment',
          date: DateTime(2026, 6, 12),
          amount: 900000,
          installmentPlanId: 'plan-1',
        ),
        _tx(
          id: 'recurring',
          date: DateTime(2026, 6, 12),
          amount: 900000,
          recurringRuleId: 'rule-1',
        ),
        _tx(
          id: 'not-completed',
          date: DateTime(2026, 6, 12),
          amount: 900000,
          isCompleted: false,
        ),
      ], _now);

      expect(
        anomalies.where(
          (a) => a.kind == SpendingAnomalyKind.isolatedTransaction,
        ),
        isEmpty,
      );
    });
  });

  group('detectSpendingAnomalies — determinismo e desempenho', () {
    test('mesma entrada produz a mesma saída, independente da ordem', () {
      final txs = [
        ..._baselineMonths(),
        for (var day = 1; day <= 12; day++)
          _tx(id: 'normal-$day', date: DateTime(2026, 5, day), amount: 10000),
        _tx(id: 'outlier-a', date: DateTime(2026, 6, 12), amount: 100000),
        _tx(id: 'outlier-b', date: DateTime(2026, 6, 13), amount: 100000),
      ];

      final first = detectSpendingAnomalies(txs, _now);
      final second = detectSpendingAnomalies(txs, _now);
      final reversed = detectSpendingAnomalies(txs.reversed.toList(), _now);

      expect(first, second);
      expect(first, reversed);
      expect(first.length, greaterThan(1));
    });

    test('20 mil transações sintéticas em até 200 ms', () {
      final txs = <TransactionModel>[];
      for (var i = 0; i < 20000; i++) {
        final dayOffset = i % 200;
        final date = _now.subtract(Duration(days: dayOffset));
        final category = i % 100;
        txs.add(
          _tx(
            id: 'perf-$i',
            date: date,
            amount: 1000 + (i % 37) * 100,
            categoryId: 'cat-$category',
          ),
        );
      }

      final stopwatch = Stopwatch()..start();
      final anomalies = detectSpendingAnomalies(txs, _now);
      stopwatch.stop();

      debugPrint(
        'detectSpendingAnomalies 20k: ${stopwatch.elapsedMilliseconds} ms '
        '(${anomalies.length} anomalias)',
      );
      expect(stopwatch.elapsedMilliseconds, lessThanOrEqualTo(200));
    });
  });
}
