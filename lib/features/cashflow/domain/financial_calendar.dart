import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';

/// Vencimento de fatura de cartão exibido no calendário.
class InvoiceDue {
  const InvoiceDue({
    required this.cardName,
    required this.dueDate,
    required this.cardId,
    required this.invoiceId,
  });

  final String cardName;
  final DateTime dueDate;
  final String cardId;
  final String invoiceId;
}

/// Tudo o que acontece em um dia do calendário financeiro.
class CalendarDay {
  CalendarDay(this.date);

  final DateTime date;
  final List<TransactionModel> transactions = [];
  final List<InvoiceDue> invoices = [];

  int get income => _sum(TransactionType.income);
  int get expense => _sum(TransactionType.expense);
  bool get hasPending => transactions.any((t) => !t.isCompleted);
  bool get isEmpty => transactions.isEmpty && invoices.isEmpty;

  int _sum(TransactionType type) => transactions
      .where((t) => t.type == type)
      .fold(0, (s, t) => s + t.amount);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Agrupa transações e vencimentos de fatura por dia dentro de [month].
/// Transferências entram na lista do dia, mas não nos totais.
Map<DateTime, CalendarDay> buildCalendarMonth(
  DateTime month,
  List<TransactionModel> transactions,
  List<InvoiceDue> invoices,
) {
  final days = <DateTime, CalendarDay>{};
  CalendarDay at(DateTime d) => days.putIfAbsent(_day(d), () => CalendarDay(_day(d)));
  bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;

  for (final t in transactions) {
    if (inMonth(t.date)) at(t.date).transactions.add(t);
  }
  for (final i in invoices) {
    if (inMonth(i.dueDate)) at(i.dueDate).invoices.add(i);
  }
  for (final d in days.values) {
    d.transactions.sort((a, b) => a.date.compareTo(b.date));
  }
  return days;
}
