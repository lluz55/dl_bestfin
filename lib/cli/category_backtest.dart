import 'dart:io';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:bestfin/features/transactions/domain/usecases/evaluate_category_prediction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';

/// `bestfin debug category-backtest` — mede o classificador de categoria no
/// banco real do usuário.
///
/// Só **lê** o banco: abre o histórico via [TransactionRepositoryImpl], roda
/// [evaluateCategoryPrediction] e escreve **apenas números agregados** em
/// [out]. Nenhuma descrição, nome, valor, conta ou id de transação/categoria é
/// impresso — nem em caso de erro (o chamador trata as exceções).
///
/// Retorna o exit code da CLI: 0 em sucesso (inclusive sem transações
/// elegíveis).
Future<int> runCategoryBacktest({
  required AppDatabase db,
  StringSink? out,
  DateTime? now,
}) async {
  final sink = out ?? stdout;

  final history = await TransactionRepositoryImpl(
    db,
  ).watchAllTransactions().first;
  final evaluation = evaluateCategoryPrediction(
    history,
    now: now ?? DateTime.now(),
  );

  sink
    ..writeln('Backtest de categoria (somente leitura)')
    ..writeln('Transações avaliadas: ${evaluation.evaluatedTransactions}')
    ..writeln(
      'Previsões: ${evaluation.predictedTransactions} '
      '(cobertura ${_percent(evaluation.coverage)})',
    )
    ..writeln(
      'Acertos: ${evaluation.hits} '
      '(acerto ${_percent(evaluation.accuracy)})',
    )
    ..writeln('Por sinal:');

  for (final source in PredictionSource.values) {
    final stats = evaluation.statsFor(source);
    sink.writeln(
      '  ${source.name.padRight(12)} '
      'previsões ${stats.predictions}  '
      'acertos ${stats.hits}  '
      'acerto ${_percent(stats.accuracy)}  '
      'cobertura ${_percent(evaluation.coverageFor(source))}',
    );
  }

  sink.writeln(
    'Cobertura sem fallback: ${_percent(evaluation.nonGeneralCoverage)}',
  );
  return 0;
}

String _percent(double value) => '${(value * 100).toStringAsFixed(1)}%';
