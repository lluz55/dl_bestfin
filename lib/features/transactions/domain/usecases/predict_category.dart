import 'dart:math' as math;

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/category_token_model.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category_by_tokens.dart';

/// Meia-vida (em dias) do decaimento de recência — compartilhada pelo
/// recomendador de sugestões (`rankQuickSuggestions`), por [predictCategory] e
/// pelo classificador por palavras: uma ocorrência de 30 dias atrás pesa metade
/// de uma de hoje.
const double recencyHalfLifeDays = 30.0;

/// Sinal que decidiu uma previsão de categoria.
///
/// A ordem de prioridade da cadeia é [rule] (regra do usuário, task 86),
/// [entity], [description], [tokens] e [general].
enum PredictionSource { rule, entity, description, tokens, general }

/// Categoria prevista e o sinal que a decidiu.
class CategoryPrediction {
  const CategoryPrediction({required this.categoryId, required this.source});

  final String categoryId;
  final PredictionSource source;
}

/// Prevê a categoria mais provável para uma nova transação, com base no
/// histórico recente, usando o mesmo score de frequência ponderada por recência
/// das sugestões. Serve de _smart default_ no "Lançamento Rápido".
///
/// Combina quatro sinais, em ordem de prioridade:
///  1. **Entidade** — se o pagador/recebedor já foi usado antes, a categoria
///     típica dele é o palpite mais forte.
///  2. **Descrição** — descrição idêntica (normalizada) a um lançamento passado.
///  3. **Palavras** — Naive Bayes sobre os tokens da descrição, que generaliza
///     entre descrições parecidas (ex.: "Uber *Trip 1234" e "Uber *Trip 9876").
///  4. **Frequência geral** — a categoria mais recorrente do tipo, como fallback.
///
/// Função pura e determinística. Retorna `null` quando não há histórico
/// suficiente (ex.: primeira transação do tipo). Use [predictCategoryWithSource]
/// quando também for necessário saber qual sinal decidiu.
String? predictCategory(
  List<TransactionModel> txs, {
  required TransactionType type,
  String? entityId,
  String? description,
  required DateTime now,
}) {
  return predictCategoryWithSource(
    txs,
    type: type,
    entityId: entityId,
    description: description,
    now: now,
  )?.categoryId;
}

/// Variante de [predictCategory] que devolve também o [PredictionSource].
///
/// `allowedCategoryIds`, quando informado, restringe todos os sinais às
/// categorias permitidas (ex.: nunca sugerir categoria arquivada/excluída).
///
/// `tokenModel` reutiliza um [CategoryTokenModel] já treinado — a GUI monta um
/// por histórico (`categoryTokenModelProvider`) para não retreinar a cada
/// tecla. `tokenClassifier` reutiliza um classificador avulso já treinado
/// (útil no backtest, que treina incrementalmente). Sem nenhum dos dois, o
/// modelo de palavras é treinado a partir de [txs] a cada chamada — o
/// comportamento de [predictCategory].
///
/// `rules` são as regras de categorização do usuário: quando uma casa com a
/// descrição (ou com `entityName`), ela vence todos os sinais estatísticos e
/// a previsão sai com [PredictionSource.rule].
CategoryPrediction? predictCategoryWithSource(
  List<TransactionModel> txs, {
  required TransactionType type,
  String? entityId,
  String? description,
  required DateTime now,
  Set<String>? allowedCategoryIds,
  TokenCategoryClassifier? tokenClassifier,
  CategoryTokenModel? tokenModel,
  List<CategorizationRule>? rules,
  String? entityName,
}) {
  if (type == TransactionType.transfer) return null;

  if (rules != null && rules.isNotEmpty) {
    final match = applyRules(
      rules,
      description: description ?? '',
      entityName: entityName,
      type: type.name,
      allowedCategoryIds: allowedCategoryIds,
    );
    if (match != null) {
      return CategoryPrediction(
        categoryId: match.categoryId,
        source: PredictionSource.rule,
      );
    }
  }

  final desc = description?.trim().toLowerCase() ?? '';
  final allowed = allowedCategoryIds;

  final Map<String, double> byEntity = {};
  final Map<String, double> byDescription = {};
  final Map<String, double> general = {};

  for (final tx in txs) {
    if (!tx.isCompleted || !tx.isConfirmed) continue;
    if (tx.type != type) continue;
    final cat = tx.categoryId;
    if (cat == null) continue;
    if (allowed != null && !allowed.contains(cat)) continue;

    final ageDays = math.max(0, now.difference(tx.date).inDays);
    final weight = math.pow(0.5, ageDays / recencyHalfLifeDays).toDouble();

    general[cat] = (general[cat] ?? 0) + weight;
    if (entityId != null && tx.entityId == entityId) {
      byEntity[cat] = (byEntity[cat] ?? 0) + weight;
    }
    if (desc.isNotEmpty && tx.description.trim().toLowerCase() == desc) {
      byDescription[cat] = (byDescription[cat] ?? 0) + weight;
    }
  }

  final entityCategory = _topKey(byEntity);
  if (entityCategory != null) {
    return CategoryPrediction(
      categoryId: entityCategory,
      source: PredictionSource.entity,
    );
  }

  final descriptionCategory = _topKey(byDescription);
  if (descriptionCategory != null) {
    return CategoryPrediction(
      categoryId: descriptionCategory,
      source: PredictionSource.description,
    );
  }

  final tokensCategory = tokenClassifier != null
      ? (tokenClassifier.type == type
            ? tokenClassifier.predict(description ?? '')
            : null)
      : tokenModel != null
      ? tokenModel.predict(type, description ?? '')
      : predictCategoryByTokens(
          txs,
          type: type,
          description: description ?? '',
          now: now,
          allowedCategoryIds: allowed,
        );
  if (tokensCategory != null) {
    return CategoryPrediction(
      categoryId: tokensCategory,
      source: PredictionSource.tokens,
    );
  }

  final generalCategory = _topKey(general);
  if (generalCategory != null) {
    return CategoryPrediction(
      categoryId: generalCategory,
      source: PredictionSource.general,
    );
  }

  return null;
}

/// Chave de maior peso acumulado, ou `null` se o mapa estiver vazio.
String? _topKey(Map<String, double> weights) {
  String? best;
  double bestWeight = 0;
  weights.forEach((key, weight) {
    if (best == null || weight > bestWeight) {
      best = key;
      bestWeight = weight;
    }
  });
  return best;
}
