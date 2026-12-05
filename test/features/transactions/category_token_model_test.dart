import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/category_token_model.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category_by_tokens.dart';

void main() {
  final now = DateTime(2026, 6, 30);

  TransactionModel tx({
    required String id,
    required String description,
    required String categoryId,
    TransactionType type = TransactionType.expense,
    int daysAgo = 1,
    bool isConfirmed = true,
  }) {
    return TransactionModel(
      id: id,
      date: now.subtract(Duration(days: daysAgo)),
      description: description,
      type: type,
      categoryId: categoryId,
      isCompleted: true,
      isConfirmed: isConfirmed,
      createdAt: now,
      updatedAt: now,
    );
  }

  final history = [
    for (var i = 0; i < 5; i++)
      tx(
        id: 'exp-$i',
        description: 'Uber Trip ${1000 + i}',
        categoryId: 'transport',
        daysAgo: i + 1,
      ),
    for (var i = 0; i < 5; i++)
      tx(
        id: 'inc-$i',
        description: 'Uber Repasse ${2000 + i}',
        categoryId: 'income-other',
        type: TransactionType.income,
        daysAgo: i + 1,
      ),
    tx(
      id: 'unconfirmed',
      description: 'Uber Trip 9999',
      categoryId: 'ignored',
      isConfirmed: false,
    ),
  ];

  test('treina uma vez e reutiliza em várias previsões', () {
    final model = CategoryTokenModel.train(history, now: now);

    expect(model.trainedTransactions, 10);
    for (var i = 0; i < 3; i++) {
      expect(
        model.predict(TransactionType.expense, 'Uber Trip 5555'),
        'transport',
      );
    }
    expect(
      model.predict(TransactionType.expense, 'Uber Trip 5555'),
      predictCategoryByTokens(
        history,
        type: TransactionType.expense,
        description: 'Uber Trip 5555',
        now: now,
      ),
    );
  });

  test('separa despesa de receita e ignora transferência', () {
    final model = CategoryTokenModel.train(history, now: now);

    expect(
      model.predict(TransactionType.income, 'Uber Repasse 7777'),
      'income-other',
    );
    expect(
      model.predict(TransactionType.income, 'Uber Trip 7777'),
      isNot('transport'),
    );
    expect(model.classifierFor(TransactionType.transfer), isNull);
    expect(model.predict(TransactionType.transfer, 'Uber Trip 7777'), isNull);
  });

  test('predictCategoryWithSource usa o modelo como sinal de palavras', () {
    final model = CategoryTokenModel.train(history, now: now);
    final prediction = predictCategoryWithSource(
      history,
      type: TransactionType.expense,
      description: 'Uber Trip 5555',
      now: now,
      tokenModel: model,
    );

    expect(prediction?.categoryId, 'transport');
    expect(prediction?.source, PredictionSource.tokens);
  });
}
