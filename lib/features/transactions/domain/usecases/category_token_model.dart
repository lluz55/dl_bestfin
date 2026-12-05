import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category_by_tokens.dart';

/// Acima deste número de transações o modelo de palavras é montado em isolate
/// (`compute`/`Isolate.run`), fora da thread de UI (ver §9 da tarefa 83).
const int kCategoryTokenModelIsolateThreshold = 5000;

/// Modelo de palavras já treinado, reutilizável entre previsões.
///
/// O treino do classificador custa O(histórico) e não muda a cada tecla: esta
/// classe monta, de uma vez, um [TokenCategoryClassifier] por tipo de transação
/// (despesa e receita nunca compartilham contagens). Quem orquestra a GUI deve
/// guardar a instância e recriá-la somente quando o histórico mudar — é o que o
/// `categoryTokenModelProvider` faz.
///
/// Função pura: sem Flutter, sem I/O e sem `DateTime.now()` interno. O [now]
/// recebido define os pesos de recência (`0.5^(idade/30)`), portanto o modelo
/// reflete o instante em que foi treinado.
class CategoryTokenModel {
  CategoryTokenModel._({
    required this.trainedAt,
    required Map<TransactionType, TokenCategoryClassifier> classifiers,
  }) : _classifiers = Map.unmodifiable(classifiers);

  /// Treina um modelo com [txs] no instante [now].
  ///
  /// Só entram transações concluídas, confirmadas, com categoria e que não são
  /// transferência (as mesmas condições de [TokenCategoryClassifier.add]).
  /// `allowedCategoryIds`, quando informado, restringe treino e sugestão.
  factory CategoryTokenModel.train(
    List<TransactionModel> txs, {
    required DateTime now,
    Set<String>? allowedCategoryIds,
  }) {
    final classifiers = <TransactionType, TokenCategoryClassifier>{
      for (final type in TransactionType.values)
        if (type != TransactionType.transfer)
          type: TokenCategoryClassifier(
            type: type,
            allowedCategoryIds: allowedCategoryIds,
          ),
    };

    for (final tx in txs) {
      classifiers[tx.type]?.add(tx, now: now);
    }

    return CategoryTokenModel._(trainedAt: now, classifiers: classifiers);
  }

  /// Instante usado para os pesos de recência deste treino.
  final DateTime trainedAt;

  final Map<TransactionType, TokenCategoryClassifier> _classifiers;

  /// Total de transações que entraram no treino (todos os tipos).
  int get trainedTransactions => _classifiers.values.fold<int>(
    0,
    (sum, classifier) => sum + classifier.trainedTransactions,
  );

  /// Classificador treinado para [type], ou `null` para transferência.
  TokenCategoryClassifier? classifierFor(TransactionType type) =>
      _classifiers[type];

  /// Categoria sugerida para [description] no contexto de [type], ou `null`
  /// quando o sinal de palavras se cala (ver [TokenCategoryClassifier.predict]).
  String? predict(TransactionType type, String description) =>
      _classifiers[type]?.predict(description);
}
