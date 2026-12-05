import 'package:bestfin/core/utils/text_fold.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';

/// Tamanho máximo do padrão de uma regra (mesmo limite da coluna).
const int kRulePatternMaxLength = 255;

/// Texto alvo é truncado antes de avaliar uma regex, para limitar o custo de
/// expressões patológicas escritas pelo usuário.
const int _kRegexInputMaxLength = 500;

/// Resultado de [applyRules]: a regra vencedora e o que ela sugere.
class RuleMatch {
  const RuleMatch({required this.rule});

  final CategorizationRule rule;

  String get categoryId => rule.categoryId;
  String? get entityId => rule.entityId;
}

/// Valida o padrão de uma regra. Retorna a mensagem de erro (pt-BR) ou `null`
/// quando a regra é válida.
String? validateRulePattern(String pattern, RuleMatchType matchType) {
  final trimmed = pattern.trim();
  if (trimmed.isEmpty) return 'Informe o texto da regra.';
  if (trimmed.length > kRulePatternMaxLength) {
    return 'O texto da regra pode ter no máximo $kRulePatternMaxLength '
        'caracteres.';
  }
  if (matchType == RuleMatchType.regex &&
      tryCompileRuleRegex(trimmed) == null) {
    return 'Expressão regular inválida.';
  }
  return null;
}

/// Compila a regex de uma regra (sem diferenciar maiúsculas). Retorna `null`
/// se a expressão for inválida — nunca lança.
RegExp? tryCompileRuleRegex(String pattern) {
  try {
    return RegExp(pattern, caseSensitive: false, unicode: true);
  } on FormatException {
    return null;
  } catch (_) {
    return null;
  }
}

/// `true` quando [rule] casa com a transação descrita pelos argumentos.
///
/// A comparação ignora maiúsculas e acentos (exceto em regex, que só ignora
/// maiúsculas e recebe o texto original). Regra inativa, com padrão vazio ou
/// regex inválida nunca casa — e nunca lança.
bool ruleMatches(
  CategorizationRule rule, {
  required String description,
  String? entityName,
  String? type,
}) {
  if (!rule.isActive) return false;
  if (rule.transactionType != null &&
      type != null &&
      rule.transactionType != type) {
    return false;
  }
  if (type == 'transfer') return false;

  final target = switch (rule.targetField) {
    RuleTargetField.description => description,
    RuleTargetField.entity => entityName ?? '',
  };
  if (target.trim().isEmpty) return false;
  final pattern = rule.pattern.trim();
  if (pattern.isEmpty) return false;

  if (rule.matchType == RuleMatchType.regex) {
    final regex = tryCompileRuleRegex(pattern);
    if (regex == null) return false;
    final input = target.length > _kRegexInputMaxLength
        ? target.substring(0, _kRegexInputMaxLength)
        : target;
    try {
      return regex.hasMatch(input);
    } catch (_) {
      return false;
    }
  }

  final foldedTarget = foldAndCollapse(target);
  final foldedPattern = foldAndCollapse(pattern);
  if (foldedPattern.isEmpty) return false;
  return switch (rule.matchType) {
    RuleMatchType.contains => foldedTarget.contains(foldedPattern),
    RuleMatchType.startsWith => foldedTarget.startsWith(foldedPattern),
    RuleMatchType.equals => foldedTarget == foldedPattern,
    RuleMatchType.regex => false,
  };
}

/// Aplica as regras do usuário a uma transação e devolve a primeira que casa,
/// em ordem crescente de prioridade (empate: a mais antiga primeiro).
///
/// `allowedCategoryIds`, quando informado, ignora regras cuja categoria não
/// existe mais / está arquivada. Função pura; nunca lança.
RuleMatch? applyRules(
  List<CategorizationRule> rules, {
  required String description,
  String? entityName,
  String? type,
  Set<String>? allowedCategoryIds,
}) {
  if (rules.isEmpty) return null;
  final ordered = [...rules]
    ..sort((a, b) {
      final byPriority = a.priority.compareTo(b.priority);
      if (byPriority != 0) return byPriority;
      return a.createdAt.compareTo(b.createdAt);
    });

  for (final rule in ordered) {
    if (allowedCategoryIds != null &&
        !allowedCategoryIds.contains(rule.categoryId)) {
      continue;
    }
    if (ruleMatches(
      rule,
      description: description,
      entityName: entityName,
      type: type,
    )) {
      return RuleMatch(rule: rule);
    }
  }
  return null;
}

/// Transações existentes que casariam com [rule] — base do "testar regra" e
/// do "aplicar às existentes". Ignora transferências, divididas (a categoria
/// fica nos splits) e as que já estão na categoria da regra quando
/// [onlyChanging] é `true`.
List<TransactionModel> transactionsMatchingRule(
  CategorizationRule rule,
  List<TransactionModel> transactions, {
  bool onlyChanging = false,
}) {
  // O teste ignora o estado ativo/inativo: o usuário quer ver o efeito da
  // regra mesmo antes de ativá-la.
  final probe = rule.copyWith(isActive: true);
  return [
    for (final tx in transactions)
      if (!tx.isSplit &&
          tx.type.name != 'transfer' &&
          (!onlyChanging || tx.categoryId != rule.categoryId) &&
          ruleMatches(
            probe,
            description: tx.description,
            entityName: tx.entity?.name,
            type: tx.type.name,
          ))
        tx,
  ];
}
