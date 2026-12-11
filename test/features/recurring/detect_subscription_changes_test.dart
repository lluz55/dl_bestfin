import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/cashflow/domain/financial_calendar.dart';
import 'package:bestfin/features/recurring/domain/usecases/detect_subscription_changes.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';

TransactionModel _tx(
  String id,
  DateTime date,
  int amount, {
  String description = 'Streaming',
  TransactionType type = TransactionType.expense,
  bool completed = true,
}) => TransactionModel(
  id: id,
  date: date,
  description: description,
  type: type,
  rawAmount: amount,
  isCompleted: completed,
  createdAt: date,
  updatedAt: date,
);

void main() {
  final now = DateTime(2026, 12, 10);

  group('detectSubscriptionChanges', () {
    test('aponta aumento de preço numa cobrança mensal', () {
      final alerts = detectSubscriptionChanges([
        _tx('1', DateTime(2026, 9, 5), 3990),
        _tx('2', DateTime(2026, 10, 5), 3990),
        _tx('3', DateTime(2026, 11, 5), 3990),
        _tx('4', DateTime(2026, 12, 5), 4490),
      ], now);
      expect(alerts, hasLength(1));
      expect(alerts.single.kind, SubscriptionAlertKind.priceIncrease);
      expect(alerts.single.previousAmount, 3990);
      expect(alerts.single.currentAmount, 4490);
      expect(alerts.single.transactionId, '4');
    });

    test('aponta cobrança duplicada', () {
      final alerts = detectSubscriptionChanges([
        _tx('1', DateTime(2026, 9, 5), 3990),
        _tx('2', DateTime(2026, 10, 5), 3990),
        _tx('3', DateTime(2026, 11, 5), 3990),
        _tx('4', DateTime(2026, 11, 7), 3990),
      ], now);
      expect(alerts.single.kind, SubscriptionAlertKind.duplicateCharge);
    });

    test('ignora variação pequena, histórico curto e gastos não mensais', () {
      expect(
        detectSubscriptionChanges([
          _tx('1', DateTime(2026, 10, 5), 10000),
          _tx('2', DateTime(2026, 11, 5), 10000),
          _tx('3', DateTime(2026, 12, 5), 10200),
        ], now),
        isEmpty,
      );
      expect(
        detectSubscriptionChanges([
          _tx('1', DateTime(2026, 11, 5), 3990),
          _tx('2', DateTime(2026, 12, 5), 9990),
        ], now),
        isEmpty,
      );
      expect(
        detectSubscriptionChanges([
          _tx('1', DateTime(2026, 12, 1), 1000, description: 'Padaria'),
          _tx('2', DateTime(2026, 12, 3), 1000, description: 'Padaria'),
          _tx('3', DateTime(2026, 12, 5), 2000, description: 'Padaria'),
        ], now),
        isEmpty,
      );
    });
  });

  test('buildCalendarMonth agrupa por dia e soma entradas/saídas', () {
    final days = buildCalendarMonth(
      DateTime(2026, 12),
      [
        _tx('1', DateTime(2026, 12, 5, 10), 1000),
        _tx('2', DateTime(2026, 12, 5, 12), 500000, type: TransactionType.income),
        _tx('3', DateTime(2026, 12, 20), 2000, completed: false),
        _tx('4', DateTime(2026, 11, 30), 9999),
      ],
      [
        InvoiceDue(
          cardName: 'Visa',
          dueDate: DateTime(2026, 12, 15),
          cardId: 'c',
          invoiceId: 'i',
        ),
      ],
    );
    expect(days.keys, hasLength(3));
    final d5 = days[DateTime(2026, 12, 5)]!;
    expect(d5.expense, 1000);
    expect(d5.income, 500000);
    expect(days[DateTime(2026, 12, 20)]!.hasPending, isTrue);
    expect(days[DateTime(2026, 12, 15)]!.invoices, hasLength(1));
  });
}
