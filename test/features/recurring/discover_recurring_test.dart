import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/recurring/domain/models/recurring_rule.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime(2026, 6, 30);

TransactionModel _tx({
  required String id,
  required DateTime date,
  required int amount,
  String description = 'Assinatura Netflix',
  TransactionType type = TransactionType.expense,
  String? categoryId = 'cat-streaming',
  String? accountId = 'acc-1',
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
    entries: accountId == null
        ? const []
        : [
            EntryModel(
              id: '$id-entry',
              transactionId: id,
              accountId: accountId,
              amount: amount,
              type: 'debit',
              createdAt: date,
            ),
          ],
  );
}

RecurringRuleModel _rule({
  String id = 'rule-1',
  String baseTransactionId = 'base-none',
  RecurringFrequency frequency = RecurringFrequency.monthly,
  int interval = 1,
  RecurringStatus status = RecurringStatus.active,
  String? description,
}) {
  return RecurringRuleModel(
    id: id,
    baseTransactionId: baseTransactionId,
    frequency: frequency,
    interval: interval,
    nextDate: _now,
    status: status,
    autoConfirm: true,
    createdAt: _now,
    updatedAt: _now,
    description: description,
  );
}

/// Seis ocorrências mensais no dia 5, de janeiro a junho.
List<TransactionModel> _monthlyHistory({
  int amount = 4990,
  String description = 'Assinatura Netflix',
  String? entityId,
  String? categoryId = 'cat-streaming',
  String? accountId = 'acc-1',
}) {
  return [
    for (var month = 1; month <= 6; month++)
      _tx(
        id: 'tx-$month',
        date: DateTime(2026, month, 5),
        amount: amount,
        description: description,
        entityId: entityId,
        categoryId: categoryId,
        accountId: accountId,
      ),
  ];
}

void main() {
  group('discoverRecurring', () {
    test('mensal regular e com valor fixo vira sugestão completa', () {
      final suggestions = discoverRecurring(_monthlyHistory(), const [], _now);

      expect(suggestions, hasLength(1));
      final suggestion = suggestions.single;

      expect(suggestion.key, 'expense|desc:assinatura netflix|monthly');
      expect(suggestion.description, 'Assinatura Netflix');
      expect(suggestion.type, TransactionType.expense);
      expect(suggestion.periodicity, RecurringPeriodicity.monthly);
      expect(suggestion.suggestedAmountInCents, 4990);
      expect(suggestion.isFixedAmount, isTrue);
      expect(suggestion.occurrenceCount, 6);
      expect(suggestion.categoryId, 'cat-streaming');
      expect(suggestion.accountId, 'acc-1');
      expect(suggestion.nextDate, DateTime(2026, 7, 5));
      expect(suggestion.confidence, closeTo(1.0, 1e-9));
      expect(
        suggestion.confidence,
        greaterThanOrEqualTo(recurringMinimumConfidence),
      );
    });

    test('mensal com valor variável sugere a mediana e marca variável', () {
      const amounts = [3000, 7000, 5000, 9000, 6000, 8000];
      final txs = [
        for (var i = 0; i < amounts.length; i++)
          _tx(id: 'tx-$i', date: DateTime(2026, i + 1, 10), amount: amounts[i]),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      expect(suggestions, hasLength(1));
      final suggestion = suggestions.single;
      expect(suggestion.periodicity, RecurringPeriodicity.monthly);
      expect(suggestion.suggestedAmountInCents, 6500);
      expect(suggestion.isFixedAmount, isFalse);
      expect(suggestion.confidence, closeTo(0.75, 1e-9));
    });

    test('semanal é reconhecida pelos intervalos de 7 dias', () {
      final txs = [
        for (final day in [2, 9, 16, 23, 30])
          _tx(id: 'tx-$day', date: DateTime(2026, 6, day), amount: 1200),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      expect(suggestions, hasLength(1));
      final suggestion = suggestions.single;
      expect(suggestion.periodicity, RecurringPeriodicity.weekly);
      expect(suggestion.nextDate, DateTime(2026, 7, 7));
      expect(suggestion.confidence, closeTo(0.4 * (5 / 6) + 0.6, 1e-9));
    });

    test('intervalos irregulares não sugerem nada', () {
      final dates = [
        DateTime(2026, 1, 1),
        DateTime(2026, 1, 21),
        DateTime(2026, 3, 2),
        DateTime(2026, 3, 22),
        DateTime(2026, 5, 1),
      ];
      final txs = [
        for (var i = 0; i < dates.length; i++)
          _tx(id: 'tx-$i', date: dates[i], amount: 4990),
      ];

      // Mediana 30 dias (cabe em mensal), mas o desvio absoluto mediano é de
      // 10 dias — acima dos 20% (6 dias) exigidos.
      expect(discoverRecurring(txs, const [], _now), isEmpty);
    });

    test('menos de três ocorrências não sugere', () {
      final txs = [
        _tx(id: 'tx-1', date: DateTime(2026, 5, 5), amount: 4990),
        _tx(id: 'tx-2', date: DateTime(2026, 6, 5), amount: 4990),
      ];

      expect(discoverRecurring(txs, const [], _now), isEmpty);
    });

    test('grupo coberto por regra ativa da mesma periodicidade é excluído', () {
      final rules = [_rule(description: 'Assinatura Netflix')];

      expect(discoverRecurring(_monthlyHistory(), rules, _now), isEmpty);
    });

    test('regra pausada não exclui o grupo', () {
      final rules = [
        _rule(
          description: 'Assinatura Netflix',
          status: RecurringStatus.paused,
        ),
      ];

      expect(discoverRecurring(_monthlyHistory(), rules, _now), hasLength(1));
    });

    test('regra ativa cobre a entidade mesmo com descrição diferente', () {
      final txs = _monthlyHistory(entityId: 'ent-netflix');
      txs.add(
        _tx(
          id: 'base-tx',
          date: DateTime(2025, 12, 5),
          amount: 4990,
          description: 'Outro texto qualquer',
          entityId: 'ent-netflix',
          recurringRuleId: 'rule-1',
        ),
      );
      final rules = [
        _rule(baseTransactionId: 'base-tx', description: 'Nome da regra'),
      ];

      expect(discoverRecurring(txs, rules, _now), isEmpty);
    });

    test('regra de periodicidade diferente não exclui o grupo', () {
      final rules = [
        _rule(
          description: 'Assinatura Netflix',
          frequency: RecurringFrequency.weekly,
        ),
      ];

      expect(discoverRecurring(_monthlyHistory(), rules, _now), hasLength(1));
    });

    test('parcelas e lançamentos de regra são ignorados', () {
      final installments = [
        for (var month = 1; month <= 6; month++)
          _tx(
            id: 'parcela-$month',
            date: DateTime(2026, month, 5),
            amount: 4990,
            installmentPlanId: 'plan-1',
          ),
      ];
      final ruleGenerated = [
        for (var month = 1; month <= 6; month++)
          _tx(
            id: 'regra-$month',
            date: DateTime(2026, month, 5),
            amount: 4990,
            recurringRuleId: 'rule-1',
          ),
      ];

      expect(discoverRecurring(installments, const [], _now), isEmpty);
      expect(discoverRecurring(ruleGenerated, const [], _now), isEmpty);
    });

    test('agrupa por entidade e usa a descrição mais frequente', () {
      final txs = [
        for (var month = 1; month <= 6; month++)
          _tx(
            id: 'tx-$month',
            date: DateTime(2026, month, 5),
            amount: 3990,
            description: month <= 4 ? 'Netflix.com' : 'NETFLIX BR',
            entityId: 'ent-netflix',
          ),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      expect(suggestions, hasLength(1));
      expect(suggestions.single.key, 'expense|entity:ent-netflix|monthly');
      expect(suggestions.single.description, 'Netflix.com');
    });

    test('receitas concluídas também são descobertas', () {
      final txs = [
        for (var month = 1; month <= 6; month++)
          _tx(
            id: 'tx-$month',
            date: DateTime(2026, month, 5),
            amount: 120000,
            description: 'Salário',
            type: TransactionType.income,
            categoryId: 'cat-salary',
          ),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      expect(suggestions, hasLength(1));
      expect(suggestions.single.type, TransactionType.income);
      expect(suggestions.single.key, 'income|desc:salario|monthly');
    });

    test('lançamentos fora da janela ou não confirmados não entram', () {
      final txs = [
        for (var month = 1; month <= 6; month++)
          _tx(
            id: 'tx-$month',
            date: DateTime(2026, month, 5),
            amount: 4990,
            isConfirmed: month != 6,
          ),
        // Dezembro de 2025: fora dos 180 dias a partir de 30/06/2026.
        _tx(id: 'antiga', date: DateTime(2025, 12, 5), amount: 4990),
        // Futuro: ainda não aconteceu.
        _tx(id: 'futura', date: DateTime(2026, 7, 5), amount: 4990),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      // Sobram janeiro a maio (5 ocorrências) — mesmo intervalo mensal.
      expect(suggestions, hasLength(1));
      expect(suggestions.single.occurrenceCount, 5);
    });

    test('é determinístico e independe da ordem de entrada', () {
      final txs = _monthlyHistory();
      final first = discoverRecurring(txs, const [], _now);
      final second = discoverRecurring(txs.reversed.toList(), const [], _now);

      expect(first.map((s) => s.key), second.map((s) => s.key));
      expect(first.map((s) => s.confidence), second.map((s) => s.confidence));
      expect(first.map((s) => s.nextDate), second.map((s) => s.nextDate));
    });

    test('ordena por confiança, ocorrências e chave', () {
      final txs = <TransactionModel>[
        ..._monthlyHistory(),
        for (var day in [2, 9, 16])
          _tx(
            id: 'sem-$day',
            date: DateTime(2026, 6, day),
            amount: 900,
            description: 'Padaria Centro',
          ),
      ];

      final suggestions = discoverRecurring(txs, const [], _now);

      expect(suggestions, hasLength(2));
      expect(suggestions.first.periodicity, RecurringPeriodicity.monthly);
      expect(suggestions.last.periodicity, RecurringPeriodicity.weekly);
    });
  });

  test('20 mil transações: discoverRecurring dentro do limite do §9', () {
    final history = <TransactionModel>[];

    // 100 grupos recorrentes mensais (6 ocorrências cada).
    for (var group = 0; group < 100; group++) {
      for (var month = 1; month <= 6; month++) {
        history.add(
          _tx(
            id: 'rec-$group-$month',
            date: DateTime(2026, month, 1 + group % 28),
            amount: 5000 + group * 100,
            description: 'Serviço $group',
            entityId: 'ent-$group',
            categoryId: 'cat-$group',
            accountId: 'acc-${group % 5}',
          ),
        );
      }
    }

    // Completa com lançamentos avulsos até 20 mil.
    for (var i = 0; history.length < 20000; i++) {
      history.add(
        _tx(
          id: 'avulso-$i',
          date: _now.subtract(Duration(days: i % 180)),
          amount: 1000 + i % 900,
          description: 'Compra avulsa $i',
          categoryId: 'cat-${i % 20}',
          accountId: 'acc-${i % 5}',
        ),
      );
    }

    // A primeira chamada paga a compilação JIT do teste; a medição abaixo é
    // do caminho já aquecido — o que o app executa ao abrir a tela.
    final warmupWatch = Stopwatch()..start();
    discoverRecurring(history, const [], _now);
    warmupWatch.stop();

    final watch = Stopwatch()..start();
    final suggestions = discoverRecurring(history, const [], _now);
    watch.stop();

    final warmupMs = warmupWatch.elapsedMicroseconds / 1000.0;
    final elapsedMs = watch.elapsedMicroseconds / 1000.0;
    debugPrint(
      '[recurring-perf] discoverRecurring com ${history.length} tx: '
      'aquecimento ${warmupMs.toStringAsFixed(2)} ms, '
      'medição ${elapsedMs.toStringAsFixed(2)} ms '
      '(limite 200 ms; ${suggestions.length} sugestões)',
    );

    expect(history, hasLength(20000));
    expect(suggestions, hasLength(100));
    expect(elapsedMs, lessThanOrEqualTo(200));
  });
}
