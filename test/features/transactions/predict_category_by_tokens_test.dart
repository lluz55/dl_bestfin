import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category_by_tokens.dart';

void main() {
  final now = DateTime(2026, 6, 30);

  TransactionModel tx({
    required String id,
    required DateTime date,
    required String description,
    required String categoryId,
    TransactionType type = TransactionType.expense,
    bool isCompleted = true,
    bool isConfirmed = true,
  }) {
    return TransactionModel(
      id: id,
      date: date,
      description: description,
      type: type,
      categoryId: categoryId,
      isCompleted: isCompleted,
      isConfirmed: isConfirmed,
      createdAt: date,
      updatedAt: date,
      entries: [
        EntryModel(
          id: '$id-e',
          transactionId: id,
          accountId: 'acc-1',
          amount: 100,
          type: type == TransactionType.income ? 'debit' : 'credit',
          createdAt: date,
        ),
      ],
    );
  }

  TokenCategoryClassifier classifierFrom(
    List<TransactionModel> history, {
    TransactionType type = TransactionType.expense,
    Set<String>? allowedCategoryIds,
  }) {
    final classifier = TokenCategoryClassifier(
      type: type,
      allowedCategoryIds: allowedCategoryIds,
    );
    for (final t in history) {
      classifier.add(t, now: now);
    }
    return classifier;
  }

  group('TokenCategoryClassifier', () {
    test('generaliza entre descrições que compartilham tokens', () {
      final history = [
        tx(
          id: '1',
          date: now.subtract(const Duration(days: 3)),
          description: 'Uber *Trip 1234',
          categoryId: 'transport',
        ),
        tx(
          id: '2',
          date: now.subtract(const Duration(days: 2)),
          description: 'Uber *Trip 5678',
          categoryId: 'transport',
        ),
        tx(
          id: '3',
          date: now.subtract(const Duration(days: 1)),
          description: 'Uber *Trip 9012',
          categoryId: 'transport',
        ),
      ];

      final classifier = classifierFrom(history);
      expect(classifier.predict('Uber *Trip 9876'), 'transport');
      expect(
        predictCategoryByTokens(
          history,
          type: TransactionType.expense,
          description: 'Uber Trip 0000',
          now: now,
        ),
        'transport',
      );
    });

    test('critério (a): não opina quando nenhum token foi visto', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: '$i',
            date: now,
            description: 'Padaria Central',
            categoryId: 'food',
          ),
      ];
      final classifier = classifierFrom(history);

      expect(classifier.predict('Zzz Desconhecido'), isNull);
      expect(classifier.scoreCategories('Zzz Desconhecido'), isEmpty);
    });

    test('critério (b): não opina abaixo de 0,60 de confiança', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(id: 'a$i', date: now, description: 'Comum', categoryId: 'a'),
        for (var i = 0; i < 3; i++)
          tx(id: 'b$i', date: now, description: 'Comum', categoryId: 'b'),
      ];
      final classifier = classifierFrom(history);

      final scores = classifier.scoreCategories('Comum');
      expect(scores, hasLength(2));
      expect(scores.first.probability, closeTo(0.5, 1e-9));
      expect(scores.last.probability, closeTo(0.5, 1e-9));
      expect(classifier.predict('Comum'), isNull);
    });

    test('critério (c): categoria com menos de 3 transações é ignorada', () {
      final history = [
        tx(id: '1', date: now, description: 'Raro', categoryId: 'x'),
        tx(id: '2', date: now, description: 'Raro', categoryId: 'x'),
      ];
      final classifier = classifierFrom(history);

      expect(classifier.predict('Raro'), isNull);
    });

    test('token visto só em categoria abaixo do mínimo não vira palpite', () {
      final history = [
        for (var i = 0; i < 2; i++)
          tx(id: 'x$i', date: now, description: 'Uber Trip', categoryId: 'x'),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'f$i',
            date: now,
            description: 'Mercado Central',
            categoryId: 'food',
          ),
      ];
      final classifier = classifierFrom(history);

      expect(classifier.predict('Uber Trip'), isNull);
    });

    test('empate é resolvido pela transação mais recente', () {
      // Pesos iguais: 4 × 0,5 (30 dias) = 8 × 0,25 (60 dias).
      final history = [
        for (var i = 0; i < 4; i++)
          tx(
            id: 'recente$i',
            date: now.subtract(const Duration(days: 30)),
            description: 'Comum',
            categoryId: 'recente',
          ),
        for (var i = 0; i < 8; i++)
          tx(
            id: 'antiga$i',
            date: now.subtract(const Duration(days: 60)),
            description: 'Comum',
            categoryId: 'antiga',
          ),
      ];
      final classifier = classifierFrom(history);

      final scores = classifier.scoreCategories('Comum');
      expect(scores.first.categoryId, 'recente');
      expect(scores.first.probability, closeTo(scores.last.probability, 1e-12));
    });

    test('empate persistente é resolvido pelo menor id', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(id: 'bbb$i', date: now, description: 'Comum', categoryId: 'bbb'),
        for (var i = 0; i < 3; i++)
          tx(id: 'aaa$i', date: now, description: 'Comum', categoryId: 'aaa'),
      ];
      final classifier = classifierFrom(history);

      final scores = classifier.scoreCategories('Comum');
      expect(scores.map((s) => s.categoryId), ['aaa', 'bbb']);
    });

    test('categoria não permitida é ignorada no treino e na sugestão', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 't$i',
            date: now,
            description: 'Uber Trip',
            categoryId: 'transport',
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'f$i',
            date: now,
            description: 'Mercado Central',
            categoryId: 'food',
          ),
      ];
      final classifier = classifierFrom(history, allowedCategoryIds: {'food'});

      expect(classifier.predict('Uber Trip'), isNull);
      expect(classifier.predict('Mercado Central'), 'food');
      expect(
        predictCategoryByTokens(
          history,
          type: TransactionType.expense,
          description: 'Uber Trip',
          now: now,
          allowedCategoryIds: {'food'},
        ),
        isNull,
      );
    });

    test('despesa e receita têm modelos separados', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 'e$i',
            date: now,
            description: 'Padaria Central',
            categoryId: 'food',
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'i$i',
            date: now,
            description: 'Salário Acme',
            categoryId: 'salary',
            type: TransactionType.income,
          ),
      ];

      final expense = classifierFrom(history);
      final income = classifierFrom(history, type: TransactionType.income);

      expect(expense.predict('Salário Acme'), isNull);
      expect(income.predict('Padaria Central'), isNull);
      expect(income.predict('Salário Acme Novo'), 'salary');
    });

    test('recência pesa: mesmo token, categoria recente vence', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 'recente$i',
            date: now,
            description: 'Uber Trip',
            categoryId: 'recente',
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'antiga$i',
            date: now.subtract(const Duration(days: 300)),
            description: 'Uber Trip',
            categoryId: 'antiga',
          ),
      ];

      expect(classifierFrom(history).predict('Uber Trip'), 'recente');
    });

    test('ignora transações pendentes, não confirmadas e sem categoria', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 'p$i',
            date: now,
            description: 'Uber Trip',
            categoryId: 'transport',
            isCompleted: false,
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'c$i',
            date: now,
            description: 'Uber Trip',
            categoryId: 'transport',
            isConfirmed: false,
          ),
      ];

      final classifier = classifierFrom(history);
      expect(classifier.isEmpty, isTrue);
      expect(classifier.predict('Uber Trip'), isNull);
    });
  });
}
