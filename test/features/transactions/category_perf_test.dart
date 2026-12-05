import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/category_token_model.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';

/// Limites folgados de propósito (§9 da tarefa 83): o objetivo é pegar uma
/// regressão de ordem de grandeza (retreinar por previsão, por exemplo), não
/// medir a máquina. Os tempos reais ficam bem abaixo destes valores.
const _maxTrainingMs = 1500.0;
const _maxPredictionMs = 50.0;

void main() {
  final now = DateTime(2026, 6, 30);

  /// Histórico sintético de 20 mil transações: oito categorias, descrições com
  /// número variável (descartado pela tokenização) e datas espalhadas em 180
  /// dias para exercitar o decaimento de recência.
  List<TransactionModel> buildHistory(int count) {
    const patterns = [
      (categoryId: 'transport', description: 'Uber Trip'),
      (categoryId: 'food', description: 'Mercado Bom Preço'),
      (categoryId: 'health', description: 'Farmácia São João'),
      (categoryId: 'housing', description: 'Aluguel Apartamento'),
      (categoryId: 'leisure', description: 'Cinema Shopping'),
      (categoryId: 'education', description: 'Curso de Inglês'),
      (categoryId: 'services', description: 'Internet Fibra'),
      (categoryId: 'pets', description: 'Ração Pet Shop'),
    ];

    return [
      for (var i = 0; i < count; i++)
        TransactionModel(
          id: 'perf-$i',
          date: now.subtract(Duration(days: i % 180)),
          description:
              '${patterns[i % patterns.length].description} ${1000 + i}',
          type: TransactionType.expense,
          categoryId: patterns[i % patterns.length].categoryId,
          isCompleted: true,
          isConfirmed: true,
          createdAt: now,
          updatedAt: now,
        ),
    ];
  }

  test('20 mil transações: treino e uma previsão dentro dos limites do §9', () {
    final history = buildHistory(20000);

    final trainingWatch = Stopwatch()..start();
    final model = CategoryTokenModel.train(history, now: now);
    trainingWatch.stop();
    final trainingMs = trainingWatch.elapsedMicroseconds / 1000.0;

    expect(model.trainedTransactions, 20000);

    // Descrição nova que compartilha tokens com o treino.
    const description = 'Uber Trip 987654';

    // Primeira previsão (caminho frio) + média de 100 previsões.
    final coldWatch = Stopwatch()..start();
    final coldPrediction = model.predict(TransactionType.expense, description);
    coldWatch.stop();
    final coldPredictionMs = coldWatch.elapsedMicroseconds / 1000.0;

    const repetitions = 100;
    final predictionWatch = Stopwatch()..start();
    String? lastPrediction;
    for (var i = 0; i < repetitions; i++) {
      lastPrediction = model.predict(TransactionType.expense, description);
    }
    predictionWatch.stop();
    final averagePredictionMs =
        predictionWatch.elapsedMicroseconds / repetitions / 1000.0;

    // Caminho real da GUI: a cadeia de sinais dos quatro níveis reutilizando o
    // modelo já treinado (sem retreinar o classificador).
    final chainWatch = Stopwatch()..start();
    final chained = predictCategoryWithSource(
      history,
      type: TransactionType.expense,
      description: description,
      now: now,
      tokenModel: model,
    );
    chainWatch.stop();
    final chainMs = chainWatch.elapsedMicroseconds / 1000.0;

    debugPrint(
      '[category-perf] treino 20000 tx: '
      '${trainingMs.toStringAsFixed(2)} ms '
      '(limite ${_maxTrainingMs.toStringAsFixed(0)} ms)',
    );
    debugPrint(
      '[category-perf] previsão fria: '
      '${coldPredictionMs.toStringAsFixed(3)} ms; '
      'média de $repetitions previsões: '
      '${averagePredictionMs.toStringAsFixed(3)} ms '
      '(limite ${_maxPredictionMs.toStringAsFixed(0)} ms)',
    );
    debugPrint(
      '[category-perf] cadeia predictCategoryWithSource (modelo pronto): '
      '${chainMs.toStringAsFixed(3)} ms '
      '(limite ${_maxPredictionMs.toStringAsFixed(0)} ms)',
    );

    expect(coldPrediction, 'transport');
    expect(lastPrediction, 'transport');
    expect(chained?.categoryId, 'transport');
    expect(chained?.source, PredictionSource.tokens);
    expect(trainingMs, lessThanOrEqualTo(_maxTrainingMs));
    expect(coldPredictionMs, lessThanOrEqualTo(_maxPredictionMs));
    expect(averagePredictionMs, lessThanOrEqualTo(_maxPredictionMs));
    expect(chainMs, lessThanOrEqualTo(_maxPredictionMs));
  });
}
