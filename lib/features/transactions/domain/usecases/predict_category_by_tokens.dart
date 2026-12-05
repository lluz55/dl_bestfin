import 'dart:math' as math;

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:bestfin/features/transactions/domain/usecases/tokenize_description.dart';

/// Probabilidade normalizada mínima para o classificador por palavras opinar.
const double kTokenCategoryMinProbability = 0.60;

/// Mínimo de transações de treino para uma categoria ser sugerida.
const int kTokenCategoryMinTransactions = 3;

/// Suavização de Laplace usada nas verossimilhanças e nos priors.
const double kTokenCategoryLaplaceAlpha = 1.0;

/// Tolerância para considerar duas probabilidades empatadas.
const double _scoreTieEpsilon = 1e-12;

/// Categoria ranqueada pelo classificador, com sua probabilidade normalizada.
class TokenCategoryScore {
  const TokenCategoryScore({
    required this.categoryId,
    required this.probability,
  });

  final String categoryId;
  final double probability;
}

/// Classificador Naive Bayes multinomial de categoria por tokens da descrição.
///
/// Treinado em memória com o histórico do próprio usuário:
///  - apenas transações `isCompleted && isConfirmed && categoryId != null`;
///  - um modelo por [type] (despesa e receita nunca compartilham contagens);
///  - cada ocorrência pesa `0.5^(idadeEmDias / recencyHalfLifeDays)`, a mesma
///    meia-vida usada por [predictCategory];
///  - contagem ponderada por (categoria, token) e prior ponderado por categoria;
///  - suavização de Laplace com α = [kTokenCategoryLaplaceAlpha], em log.
///
/// `allowedCategoryIds`, quando informado, restringe treino e sugestão às
/// categorias permitidas — categorias arquivadas/excluídas nunca são sugeridas.
///
/// O classificador é mutável durante o treino (`add`), mas a previsão é pura e
/// determinística. Empates são resolvidos pela categoria com transação mais
/// recente e, persistindo, pelo menor `categoryId` lexicográfico.
class TokenCategoryClassifier {
  TokenCategoryClassifier({required this.type, Set<String>? allowedCategoryIds})
    : _allowedCategoryIds = allowedCategoryIds == null
          ? null
          : Set.unmodifiable(allowedCategoryIds);

  /// Tipo de transação deste modelo (um modelo por tipo).
  final TransactionType type;

  final Set<String>? _allowedCategoryIds;

  final Map<String, double> _categoryWeights = {};
  final Map<String, int> _categoryCounts = {};
  final Map<String, DateTime> _lastDates = {};
  final Map<String, Map<String, double>> _tokenWeights = {};
  final Map<String, double> _tokenTotals = {};
  final Set<String> _vocabulary = {};

  int _trainedTransactions = 0;

  /// Quantas transações entraram no treino.
  int get trainedTransactions => _trainedTransactions;

  /// `true` enquanto nenhuma transação válida foi adicionada.
  bool get isEmpty => _trainedTransactions == 0;

  /// Adiciona uma transação ao treino, se ela for válida para este modelo.
  ///
  /// Retorna `false` quando a transação é de outro tipo, não está concluída/
  /// confirmada, não tem categoria ou pertence a uma categoria não permitida.
  bool add(TransactionModel tx, {required DateTime now}) {
    if (tx.type != type) return false;
    if (!tx.isCompleted || !tx.isConfirmed) return false;

    final categoryId = tx.categoryId;
    if (categoryId == null) return false;
    final allowed = _allowedCategoryIds;
    if (allowed != null && !allowed.contains(categoryId)) return false;

    final tokens = tokenizeDescription(tx.description);
    final ageDays = math.max(0, now.difference(tx.date).inDays);
    final weight = math.pow(0.5, ageDays / recencyHalfLifeDays).toDouble();

    _categoryWeights[categoryId] = (_categoryWeights[categoryId] ?? 0) + weight;
    _categoryCounts[categoryId] = (_categoryCounts[categoryId] ?? 0) + 1;

    final lastDate = _lastDates[categoryId];
    if (lastDate == null || tx.date.isAfter(lastDate)) {
      _lastDates[categoryId] = tx.date;
    }

    final counts = _tokenWeights.putIfAbsent(categoryId, () => {});
    var tokenTotal = _tokenTotals[categoryId] ?? 0;
    for (final token in tokens) {
      counts[token] = (counts[token] ?? 0) + weight;
      tokenTotal += weight;
      _vocabulary.add(token);
    }
    _tokenTotals[categoryId] = tokenTotal;

    _trainedTransactions++;
    return true;
  }

  /// Categoria sugerida para [description], ou `null` quando o sinal se cala.
  ///
  /// Opina somente se:
  ///  (a) ao menos um token da descrição já apareceu no treino;
  ///  (b) a probabilidade normalizada da melhor categoria é ≥
  ///      [kTokenCategoryMinProbability];
  ///  (c) a categoria tem pelo menos [kTokenCategoryMinTransactions]
  ///      transações no treino.
  String? predict(String description) {
    final scores = scoreCategories(description);
    if (scores.isEmpty) return null;

    final best = scores.first;
    if (best.probability + _scoreTieEpsilon < kTokenCategoryMinProbability) {
      return null;
    }
    return best.categoryId;
  }

  /// Ranking determinístico das categorias elegíveis para [description].
  ///
  /// Devolve lista vazia quando nenhum token da descrição foi visto em uma
  /// categoria elegível (critério (a)). Não aplica o limiar de confiança —
  /// [predict] é quem decide se vale sugerir.
  List<TokenCategoryScore> scoreCategories(String description) {
    final queryTokens = tokenizeDescription(
      description,
    ).where(_vocabulary.contains).toList();
    if (queryTokens.isEmpty) return const [];

    final candidates = _categoryWeights.keys
        .where(
          (categoryId) =>
              (_categoryCounts[categoryId] ?? 0) >=
              kTokenCategoryMinTransactions,
        )
        .toList();

    // Um token visto apenas em categorias abaixo do mínimo de transações não
    // é evidência suficiente: sem isso, o prior sozinho viraria palpite.
    final hasEvidence = candidates.any(
      (categoryId) => queryTokens.any(
        (token) => (_tokenWeights[categoryId]?[token] ?? 0) > 0,
      ),
    );
    if (!hasEvidence) return const [];

    final vocabularySize = _vocabulary.length;
    final totalWeight = _categoryWeights.values.fold<double>(
      0,
      (sum, weight) => sum + weight,
    );

    final logScores = <String, double>{};
    for (final categoryId in candidates) {
      final prior =
          ((_categoryWeights[categoryId] ?? 0) + kTokenCategoryLaplaceAlpha) /
          (totalWeight + kTokenCategoryLaplaceAlpha * candidates.length);
      var logScore = math.log(prior);

      final counts = _tokenWeights[categoryId] ?? const <String, double>{};
      final denominator =
          (_tokenTotals[categoryId] ?? 0) +
          kTokenCategoryLaplaceAlpha * vocabularySize;
      for (final token in queryTokens) {
        final count = counts[token] ?? 0;
        logScore += math.log(
          (count + kTokenCategoryLaplaceAlpha) / denominator,
        );
      }
      logScores[categoryId] = logScore;
    }

    // Softmax numericamente estável (subtrai o maior log).
    final maxLog = logScores.values.reduce(math.max);
    final exponentials = <String, double>{
      for (final entry in logScores.entries)
        entry.key: math.exp(entry.value - maxLog),
    };
    final total = exponentials.values.fold<double>(
      0,
      (sum, value) => sum + value,
    );

    final scores = [
      for (final entry in exponentials.entries)
        TokenCategoryScore(
          categoryId: entry.key,
          probability: entry.value / total,
        ),
    ]..sort(_compareScores);

    return List.unmodifiable(scores);
  }

  /// Ordena por probabilidade decrescente; empate pela transação mais recente
  /// da categoria e, persistindo, pelo menor `categoryId`.
  int _compareScores(TokenCategoryScore a, TokenCategoryScore b) {
    final delta = b.probability - a.probability;
    if (delta > _scoreTieEpsilon) return 1;
    if (delta < -_scoreTieEpsilon) return -1;

    final dateA = _lastDates[a.categoryId];
    final dateB = _lastDates[b.categoryId];
    if (dateA != null && dateB != null && dateA != dateB) {
      return dateB.compareTo(dateA);
    }
    return a.categoryId.compareTo(b.categoryId);
  }
}

/// Atalho puro: treina um [TokenCategoryClassifier] com [txs] e prevê.
String? predictCategoryByTokens(
  List<TransactionModel> txs, {
  required TransactionType type,
  required String description,
  required DateTime now,
  Set<String>? allowedCategoryIds,
}) {
  final classifier = TokenCategoryClassifier(
    type: type,
    allowedCategoryIds: allowedCategoryIds,
  );
  for (final tx in txs) {
    classifier.add(tx, now: now);
  }
  return classifier.predict(description);
}
