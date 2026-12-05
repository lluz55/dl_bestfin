import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';

void main() {
  final now = DateTime(2026, 6, 30);

  TransactionModel tx({
    required String id,
    required DateTime date,
    required String description,
    required int amount,
    required String categoryId,
    String accountId = 'acc-1',
    String? entityId,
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
      entityId: entityId,
      isCompleted: isCompleted,
      isConfirmed: isConfirmed,
      createdAt: date,
      updatedAt: date,
      entries: [
        EntryModel(
          id: '$id-e',
          transactionId: id,
          accountId: accountId,
          amount: amount,
          type: type == TransactionType.income ? 'debit' : 'credit',
          createdAt: date,
        ),
      ],
    );
  }

  group('predictCategory', () {
    test('retorna null sem histórico', () {
      expect(
        predictCategory(const [], type: TransactionType.expense, now: now),
        isNull,
      );
    });

    test('retorna null para transferência', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'x',
          amount: 100,
          categoryId: 'cat-food',
        ),
      ];
      expect(
        predictCategory(history, type: TransactionType.transfer, now: now),
        isNull,
      );
    });

    test('sem sinal de entidade/descrição, usa a categoria mais frequente', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'a',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '2',
          date: now,
          description: 'b',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '3',
          date: now,
          description: 'c',
          amount: 100,
          categoryId: 'transport',
        ),
      ];
      expect(
        predictCategory(history, type: TransactionType.expense, now: now),
        'food',
      );
    });

    test('entidade conhecida vence a frequência geral', () {
      final history = [
        // "food" é mais frequente no geral...
        tx(
          id: '1',
          date: now,
          description: 'a',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '2',
          date: now,
          description: 'b',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '3',
          date: now,
          description: 'c',
          amount: 100,
          categoryId: 'food',
        ),
        // ...mas a entidade e-42 sempre foi "pets".
        tx(
          id: '4',
          date: now,
          description: 'petshop',
          amount: 100,
          categoryId: 'pets',
          entityId: 'e-42',
        ),
      ];
      expect(
        predictCategory(
          history,
          type: TransactionType.expense,
          entityId: 'e-42',
          now: now,
        ),
        'pets',
      );
    });

    test('descrição idêntica é usada quando não há sinal de entidade', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'a',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '2',
          date: now,
          description: 'a',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '3',
          date: now,
          description: 'Conta de luz',
          amount: 100,
          categoryId: 'utilities',
        ),
      ];
      expect(
        predictCategory(
          history,
          type: TransactionType.expense,
          description: '  conta de LUZ ',
          now: now,
        ),
        'utilities',
      );
    });

    test('ignora transações pendentes/não confirmadas', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'a',
          amount: 100,
          categoryId: 'pending-only',
          isCompleted: false,
        ),
        tx(
          id: '2',
          date: now,
          description: 'b',
          amount: 100,
          categoryId: 'unconfirmed-only',
          isConfirmed: false,
        ),
      ];
      expect(
        predictCategory(history, type: TransactionType.expense, now: now),
        isNull,
      );
    });

    test('só considera o tipo pedido', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'salário',
          amount: 100,
          categoryId: 'salary',
          type: TransactionType.income,
        ),
      ];
      expect(
        predictCategory(history, type: TransactionType.expense, now: now),
        isNull,
      );
      expect(
        predictCategory(history, type: TransactionType.income, now: now),
        'salary',
      );
    });
  });

  group('predictCategoryWithSource', () {
    test('entidade vence descrição idêntica', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'Mercado Central',
          amount: 100,
          categoryId: 'food',
        ),
        tx(
          id: '2',
          date: now,
          description: 'Ração',
          amount: 100,
          categoryId: 'pets',
          entityId: 'e-1',
        ),
      ];

      final prediction = predictCategoryWithSource(
        history,
        type: TransactionType.expense,
        entityId: 'e-1',
        description: 'Mercado Central',
        now: now,
      );
      expect(prediction?.categoryId, 'pets');
      expect(prediction?.source, PredictionSource.entity);
      expect(
        predictCategory(
          history,
          type: TransactionType.expense,
          entityId: 'e-1',
          description: 'Mercado Central',
          now: now,
        ),
        'pets',
      );
    });

    test('descrição idêntica vence o sinal de palavras', () {
      final history = [
        tx(
          id: '1',
          date: now,
          description: 'Mercado Central',
          amount: 100,
          categoryId: 'food',
        ),
        // O token "mercado" aponta para transport, mas a descrição exata
        // "Mercado Central" já foi vista como food.
        for (var i = 0; i < 3; i++)
          tx(
            id: 't$i',
            date: now,
            description: 'Mercado Norte',
            amount: 100,
            categoryId: 'transport',
          ),
      ];

      final prediction = predictCategoryWithSource(
        history,
        type: TransactionType.expense,
        description: 'Mercado Central',
        now: now,
      );
      expect(prediction?.categoryId, 'food');
      expect(prediction?.source, PredictionSource.description);
    });

    test('palavras vencem a frequência geral', () {
      final history = [
        for (var i = 0; i < 6; i++)
          tx(
            id: 'f$i',
            date: now,
            description: 'Mercado Norte $i',
            amount: 100,
            categoryId: 'food',
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 't$i',
            date: now,
            description: 'Uber Trip 111$i',
            amount: 100,
            categoryId: 'transport',
          ),
      ];

      final prediction = predictCategoryWithSource(
        history,
        type: TransactionType.expense,
        description: 'Uber Trip 9999',
        now: now,
      );
      expect(prediction?.categoryId, 'transport');
      expect(prediction?.source, PredictionSource.tokens);
    });

    test('frequência geral é o último recurso', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 'f$i',
            date: now,
            description: 'Mercado Norte $i',
            amount: 100,
            categoryId: 'food',
          ),
      ];

      final prediction = predictCategoryWithSource(
        history,
        type: TransactionType.expense,
        description: 'Zzz sem tokens conhecidos',
        now: now,
      );
      expect(prediction?.categoryId, 'food');
      expect(prediction?.source, PredictionSource.general);
    });

    test('allowedCategoryIds restringe todos os sinais', () {
      final history = [
        for (var i = 0; i < 3; i++)
          tx(
            id: 't$i',
            date: now,
            description: 'Uber Trip $i',
            amount: 100,
            categoryId: 'transport',
            entityId: 'e-transport',
          ),
        for (var i = 0; i < 3; i++)
          tx(
            id: 'f$i',
            date: now,
            description: 'Mercado Norte $i',
            amount: 100,
            categoryId: 'food',
          ),
      ];

      final prediction = predictCategoryWithSource(
        history,
        type: TransactionType.expense,
        entityId: 'e-transport',
        description: 'Uber Trip 9999',
        now: now,
        allowedCategoryIds: {'food'},
      );
      expect(prediction?.categoryId, 'food');
      expect(prediction?.source, PredictionSource.general);
    });
  });
}
