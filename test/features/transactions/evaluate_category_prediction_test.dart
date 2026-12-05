import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/evaluate_category_prediction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';

void main() {
  final now = DateTime(2026, 6, 30);
  final firstDate = now.subtract(const Duration(days: 199));

  TransactionModel tx({
    required String id,
    required DateTime date,
    required String description,
    required String categoryId,
    TransactionType type = TransactionType.expense,
    bool isCompleted = true,
    bool isConfirmed = true,
    String? entityId,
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
          accountId: 'acc-1',
          amount: 100,
          type: type == TransactionType.income ? 'debit' : 'credit',
          createdAt: date,
        ),
      ],
    );
  }

  /// Histórico sintético determinístico: cinco categorias intercaladas, cada
  /// descrição com um número variável (que a tokenização descarta).
  List<TransactionModel> buildHistory() {
    const patterns = [
      (categoryId: 'transport', description: 'Uber *Trip'),
      (categoryId: 'food', description: 'Mercado Bom Preço'),
      (categoryId: 'health', description: 'Farmácia São João'),
      (categoryId: 'housing', description: 'Aluguel Apartamento'),
      (categoryId: 'leisure', description: 'Cinema Shopping'),
    ];

    return [
      for (var i = 0; i < 200; i++)
        tx(
          id: 'tx-$i',
          date: firstDate.add(Duration(days: i)),
          description:
              '${patterns[i % patterns.length].description} ${1000 + i}',
          categoryId: patterns[i % patterns.length].categoryId,
        ),
    ];
  }

  /// Variação do histórico trocando completamente o trecho posterior ao
  /// índice 100, para provar que ele não influencia previsões anteriores.
  List<TransactionModel> buildHistoryWithDifferentFuture() {
    final prefix = buildHistory().take(100).toList();
    return [
      ...prefix,
      for (var i = 100; i < 200; i++)
        tx(
          id: 'tx-$i',
          date: firstDate.add(Duration(days: i)),
          description: 'Ginásio Academia ${5000 + i}',
          categoryId: 'fitness',
        ),
    ];
  }

  group('evaluateCategoryPrediction', () {
    test('atinge ≥ 80% de acerto no sinal de palavras', () {
      final evaluation = evaluateCategoryPrediction(buildHistory(), now: now);

      expect(evaluation.evaluatedTransactions, 200);
      expect(evaluation.predictedTransactions, greaterThan(0));

      final tokens = evaluation.statsFor(PredictionSource.tokens);
      expect(
        tokens.predictions,
        greaterThan(50),
        reason: evaluation.bySource.entries
            .map((e) => '${e.key.name}: ${e.value.predictions}/${e.value.hits}')
            .join(', '),
      );
      expect(tokens.accuracy, greaterThanOrEqualTo(0.80));
      expect(evaluation.nonGeneralCoverage, greaterThan(0.3));

      // As estatísticas por sinal somam o total de previsões.
      final totalPredictions = evaluation.bySource.values.fold<int>(
        0,
        (sum, stats) => sum + stats.predictions,
      );
      expect(totalPredictions, evaluation.predictedTransactions);
    });

    test('cobertura e acerto por sinal são consistentes', () {
      final evaluation = evaluateCategoryPrediction(buildHistory(), now: now);

      for (final source in PredictionSource.values) {
        final stats = evaluation.statsFor(source);
        expect(stats.hits, lessThanOrEqualTo(stats.predictions));
        expect(stats.accuracy, inInclusiveRange(0, 1));
        expect(evaluation.coverageFor(source), inInclusiveRange(0, 1));
      }
      expect(evaluation.coverage, inInclusiveRange(0, 1));
      expect(evaluation.nonGeneralCoverage, inInclusiveRange(0, 1));
      expect(evaluation.accuracy, inInclusiveRange(0, 1));
    });

    test('nenhuma previsão usa dados futuros', () {
      final fullEvaluation = evaluateCategoryPrediction(
        buildHistory(),
        now: now,
      );
      final prefixEvaluation = evaluateCategoryPrediction(
        buildHistory().take(100).toList(),
        now: now,
      );
      final mutatedEvaluation = evaluateCategoryPrediction(
        buildHistoryWithDifferentFuture(),
        now: now,
      );

      final prefixRecords = {
        for (final record in prefixEvaluation.records)
          record.transactionId: record,
      };

      var compared = 0;
      for (final record in fullEvaluation.records) {
        final prefixRecord = prefixRecords[record.transactionId];
        if (prefixRecord == null) continue;
        compared++;
        expect(
          record.predictedCategoryId,
          prefixRecord.predictedCategoryId,
          reason: 'previsão de ${record.transactionId} mudou com dados futuros',
        );
        expect(record.source, prefixRecord.source);
      }
      expect(compared, 100);

      // Trocar completamente o futuro também não altera as previsões antigas.
      for (final record in mutatedEvaluation.records) {
        final prefixRecord = prefixRecords[record.transactionId];
        if (prefixRecord == null) continue;
        expect(record.predictedCategoryId, prefixRecord.predictedCategoryId);
        expect(record.source, prefixRecord.source);
      }
    });

    test('ordem cronológica determinística em datas iguais', () {
      final date = now.subtract(const Duration(days: 1));
      final history = [
        tx(
          id: 'b',
          date: date,
          description: 'Mercado Central',
          categoryId: 'food',
        ),
        tx(
          id: 'a',
          date: date,
          description: 'Uber Trip',
          categoryId: 'transport',
        ),
      ];
      final reversed = history.reversed.toList();

      final first = evaluateCategoryPrediction(history, now: now);
      final second = evaluateCategoryPrediction(reversed, now: now);

      expect(first.records.map((r) => r.transactionId), ['a', 'b']);
      expect(second.records.map((r) => r.transactionId), ['a', 'b']);
      expect(first.records[0].hasPrediction, isFalse);
      expect(first.records[1].hasPrediction, isTrue);
    });
  });
}
