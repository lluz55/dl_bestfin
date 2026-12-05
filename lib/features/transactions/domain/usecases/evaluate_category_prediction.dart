import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category_by_tokens.dart';

/// Acerto e volume de previsões de um único [PredictionSource].
class PredictionSignalStats {
  const PredictionSignalStats({required this.predictions, required this.hits});

  /// Quantas transações este sinal previu.
  final int predictions;

  /// Quantas dessas previsões acertaram a categoria real.
  final int hits;

  /// Acerto do sinal (`0` quando ele não opinou nenhuma vez).
  double get accuracy => predictions == 0 ? 0 : hits / predictions;
}

/// Resultado da previsão para uma transação do histórico.
///
/// `source`/`predictedCategoryId` são `null` quando nenhum sinal opinou.
class CategoryPredictionRecord {
  const CategoryPredictionRecord({
    required this.transactionId,
    required this.expectedCategoryId,
    required this.predictedCategoryId,
    required this.source,
  });

  final String transactionId;
  final String expectedCategoryId;
  final String? predictedCategoryId;
  final PredictionSource? source;

  bool get hasPrediction => predictedCategoryId != null;

  bool get isHit => predictedCategoryId == expectedCategoryId;
}

/// Resultado imutável do backtest de categoria por palavras.
///
/// A cobertura é a fração das transações avaliadas em que algum sinal opinou;
/// o acerto é calculado por sinal em [bySource] e no total.
class CategoryPredictionEvaluation {
  CategoryPredictionEvaluation._({
    required this.evaluatedTransactions,
    required this.records,
    required this.bySource,
  });

  /// Transações elegíveis avaliadas (concluídas, confirmadas, com categoria e
  /// que não são transferência).
  final int evaluatedTransactions;

  /// Previsão de cada transação, na ordem cronológica em que foi feita.
  final List<CategoryPredictionRecord> records;

  /// Estatísticas por sinal — todos os quatro sinais sempre presentes.
  final Map<PredictionSource, PredictionSignalStats> bySource;

  /// Quantas transações receberam alguma sugestão.
  int get predictedTransactions =>
      records.where((record) => record.hasPrediction).length;

  /// Fração das transações avaliadas em que algum sinal opinou.
  double get coverage => evaluatedTransactions == 0
      ? 0
      : predictedTransactions / evaluatedTransactions;

  /// Quantas dessas previsões acertaram a categoria real.
  int get hits => records.where((record) => record.isHit).length;

  /// Acerto geral entre as previsões feitas.
  double get accuracy {
    if (predictedTransactions == 0) return 0;
    return hits / predictedTransactions;
  }

  /// Estatísticas de [source].
  PredictionSignalStats statsFor(PredictionSource source) =>
      bySource[source] ?? const PredictionSignalStats(predictions: 0, hits: 0);

  /// Fração das transações avaliadas cobertas por [source].
  double coverageFor(PredictionSource source) {
    if (evaluatedTransactions == 0) return 0;
    return statsFor(source).predictions / evaluatedTransactions;
  }

  /// Cobertura de qualquer sinal que não seja o fallback de frequência geral.
  double get nonGeneralCoverage {
    if (evaluatedTransactions == 0) return 0;
    final covered = records
        .where(
          (record) =>
              record.hasPrediction && record.source != PredictionSource.general,
        )
        .length;
    return covered / evaluatedTransactions;
  }
}

/// Backtest do classificador de categoria: percorre [history] em ordem
/// cronológica e prevê cada transação usando **somente** as anteriores.
///
/// Só entram na avaliação transações concluídas, confirmadas, com categoria e
/// que não são transferência — as mesmas condições de treino. O desempate da
/// ordem cronológica é por `id`, para que datas iguais não dependam da ordem de
/// entrada. Função pura: não lê banco, não usa `DateTime.now()` e não registra
/// descrições.
CategoryPredictionEvaluation evaluateCategoryPrediction(
  List<TransactionModel> history, {
  required DateTime now,
  Set<String>? allowedCategoryIds,
}) {
  final ordered = [...history]
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  final prefixes = <TransactionType, List<TransactionModel>>{};
  final classifiers = <TransactionType, TokenCategoryClassifier>{};
  final records = <CategoryPredictionRecord>[];

  for (final tx in ordered) {
    if (tx.type == TransactionType.transfer) continue;
    if (!tx.isCompleted || !tx.isConfirmed) continue;

    final expectedCategoryId = tx.categoryId;
    if (expectedCategoryId == null) continue;

    final classifier = classifiers.putIfAbsent(
      tx.type,
      () => TokenCategoryClassifier(
        type: tx.type,
        allowedCategoryIds: allowedCategoryIds,
      ),
    );

    final prediction = predictCategoryWithSource(
      prefixes[tx.type] ?? const [],
      type: tx.type,
      entityId: tx.entityId,
      description: tx.description,
      now: now,
      allowedCategoryIds: allowedCategoryIds,
      tokenClassifier: classifier,
    );

    records.add(
      CategoryPredictionRecord(
        transactionId: tx.id,
        expectedCategoryId: expectedCategoryId,
        predictedCategoryId: prediction?.categoryId,
        source: prediction?.source,
      ),
    );

    // Só depois de prever a transação atual ela entra no histórico do modelo.
    (prefixes[tx.type] ??= []).add(tx);
    classifier.add(tx, now: now);
  }

  return CategoryPredictionEvaluation._(
    evaluatedTransactions: records.length,
    records: List.unmodifiable(records),
    bySource: Map.unmodifiable(_buildStats(records)),
  );
}

Map<PredictionSource, PredictionSignalStats> _buildStats(
  List<CategoryPredictionRecord> records,
) {
  final predictions = {for (final source in PredictionSource.values) source: 0};
  final hits = {for (final source in PredictionSource.values) source: 0};

  for (final record in records) {
    final source = record.source;
    if (source == null) continue;
    predictions[source] = predictions[source]! + 1;
    if (record.isHit) hits[source] = hits[source]! + 1;
  }

  return {
    for (final source in PredictionSource.values)
      source: PredictionSignalStats(
        predictions: predictions[source]!,
        hits: hits[source]!,
      ),
  };
}
