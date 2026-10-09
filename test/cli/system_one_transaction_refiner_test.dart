import 'package:bestfin/cli/parse_result.dart';
import 'package:bestfin/cli/system_one_transaction_refiner.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/intelligence/domain/system_one.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClient implements SystemOneClient {
  _FakeClient(this.handler);

  final Future<SystemOneResponse> Function(SystemOneRequest request) handler;
  SystemOneRequest? lastRequest;

  @override
  Future<SystemOneResponse> evaluate(SystemOneRequest request) {
    lastRequest = request;
    return handler(request);
  }
}

ParsedTransaction _base() => ParsedTransaction(
  type: TransactionType.expense,
  amountCents: 5000,
  accountId: 'account',
  description: 'mercado',
  confidences: {
    'type': FieldConfidence.medium,
    'category': FieldConfidence.low,
  },
  rawPhrase: 'mercado 50',
);

final _categories = [
  Category(
    id: 'food',
    name: 'Alimentação',
    icon: 'food',
    color: 'red',
    type: 'expense',
    isSystem: false,
    isArchived: false,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
  Category(
    id: 'salary',
    name: 'Salário',
    icon: 'money',
    color: 'green',
    type: 'income',
    isSystem: false,
    isArchived: false,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
];

void main() {
  test('aplica tipo e categoria com alta confiança', () async {
    final client = _FakeClient(
      (_) async => const SystemOneResponse(
        model: 'jev',
        answers: {
          SystemOneTransactionRefiner.typeQuestionId: ChoiceAnswer(
            choice: 'expense',
            probabilities: {'expense': 0.95, 'income': 0.03, 'transfer': 0.02},
            confidence: 0.9,
          ),
          SystemOneTransactionRefiner.categoryQuestionId: ChoiceAnswer(
            choice: 'food',
            probabilities: {'food': 1},
            confidence: 0.95,
          ),
        },
      ),
    );

    final result = await SystemOneTransactionRefiner(
      client: client,
      model: 'jev-latest',
    ).refine(_base(), 'mercado 50', categories: _categories);

    expect(result?.type, TransactionType.expense);
    expect(result?.categoryId, 'food');
    expect(result?.confidenceFor('category'), FieldConfidence.high);
    expect(client.lastRequest?.model, 'jev-latest');
    final category =
        client.lastRequest?.questions['category'] as ChoiceQuestion;
    expect(category.criteria.keys, ['food']);
  });

  test('baixa confiança preserva resultado heurístico', () async {
    final client = _FakeClient(
      (_) async => const SystemOneResponse(
        model: 'local',
        answers: {
          SystemOneTransactionRefiner.typeQuestionId: ChoiceAnswer(
            choice: 'income',
            probabilities: {'expense': 0.45, 'income': 0.55},
            confidence: 0.1,
          ),
          SystemOneTransactionRefiner.categoryQuestionId: ChoiceAnswer(
            choice: 'food',
            probabilities: {'food': 1},
            confidence: 0.1,
          ),
        },
      ),
    );

    final result = await SystemOneTransactionRefiner(
      client: client,
      model: 'local',
    ).refine(_base(), 'mercado 50', categories: _categories);

    expect(result?.type, TransactionType.expense);
    expect(result?.categoryId, isNull);
    expect(result?.confidenceFor('category'), FieldConfidence.low);
  });

  test('falha do backend retorna null para permitir fallback', () async {
    final client = _FakeClient((_) async => throw Exception('offline'));

    final result = await SystemOneTransactionRefiner(
      client: client,
      model: 'local',
    ).refine(_base(), 'mercado 50', categories: _categories);

    expect(result, isNull);
  });
}
