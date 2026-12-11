import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/cashflow/domain/financial_calendar.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Dias do mês (chave: primeiro dia do mês) com transações e faturas.
final financialCalendarProvider =
    StreamProvider.family<Map<DateTime, CalendarDay>, DateTime>((
      ref,
      month,
    ) async* {
      final db = ref.watch(databaseProvider);
      final cards = await db.creditCardsDao.watchAllCreditCards().first;
      final cardNames = {for (final c in cards) c.id: c.name};
      final start = DateTime(month.year, month.month);
      final end = DateTime(month.year, month.month + 1).subtract(
        const Duration(microseconds: 1),
      );

      final allInvoices = await db.invoicesDao.watchAllInvoices().first;
      final invoices = [
        for (final i in allInvoices)
          if (i.status != 'paid')
            InvoiceDue(
              cardName: cardNames[i.creditCardId] ?? 'Cartão',
              dueDate: i.dueDate,
              cardId: i.creditCardId,
              invoiceId: i.id,
            ),
      ];

      yield* ref
          .watch(transactionRepositoryProvider)
          .watchTransactionsWithFilters(startDate: start, endDate: end)
          .map((txs) => buildCalendarMonth(month, txs, invoices));
    });
