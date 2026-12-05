import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:flutter_test/flutter_test.dart';

CategorizationRule rule({
  String id = 'r1',
  required String pattern,
  RuleMatchType matchType = RuleMatchType.contains,
  RuleTargetField targetField = RuleTargetField.description,
  String? transactionType,
  String categoryId = 'cat-1',
  String? entityId,
  int priority = 0,
  bool isActive = true,
  DateTime? createdAt,
}) {
  final created = createdAt ?? DateTime(2026, 1, 1);
  return CategorizationRule(
    id: id,
    pattern: pattern,
    matchType: matchType,
    targetField: targetField,
    transactionType: transactionType,
    categoryId: categoryId,
    entityId: entityId,
    priority: priority,
    isActive: isActive,
    createdAt: created,
    updatedAt: created,
  );
}

void main() {
  group('ruleMatches', () {
    test('contém ignora caixa, acento e espaços extras', () {
      final r = rule(pattern: 'padaria sao joao');
      expect(ruleMatches(r, description: 'PADARIA  SÃO JOÃO 123'), isTrue);
      expect(ruleMatches(r, description: 'Mercado'), isFalse);
    });

    test('começa com e é igual a', () {
      final starts = rule(pattern: 'uber', matchType: RuleMatchType.startsWith);
      expect(ruleMatches(starts, description: 'Uber *Trip'), isTrue);
      expect(ruleMatches(starts, description: 'Pagto Uber'), isFalse);

      final equals = rule(pattern: 'Netflix', matchType: RuleMatchType.equals);
      expect(ruleMatches(equals, description: 'netflix'), isTrue);
      expect(ruleMatches(equals, description: 'netflix.com'), isFalse);
    });

    test('regex casa sem diferenciar maiúsculas', () {
      final r = rule(pattern: r'uber|99\s?app', matchType: RuleMatchType.regex);
      expect(ruleMatches(r, description: 'UBER TRIP'), isTrue);
      expect(ruleMatches(r, description: '99 App corrida'), isTrue);
      expect(ruleMatches(r, description: 'Táxi'), isFalse);
    });

    test('regex inválida nunca casa nem lança', () {
      final r = rule(pattern: '(', matchType: RuleMatchType.regex);
      expect(ruleMatches(r, description: '('), isFalse);
    });

    test('regra inativa ou com padrão vazio não casa', () {
      expect(
        ruleMatches(
          rule(pattern: 'uber', isActive: false),
          description: 'uber',
        ),
        isFalse,
      );
      expect(ruleMatches(rule(pattern: '   '), description: 'uber'), isFalse);
    });

    test('respeita o tipo da transação e nunca casa transferência', () {
      final r = rule(pattern: 'pix', transactionType: 'income');
      expect(ruleMatches(r, description: 'pix', type: 'income'), isTrue);
      expect(ruleMatches(r, description: 'pix', type: 'expense'), isFalse);
      expect(
        ruleMatches(
          rule(pattern: 'pix'),
          description: 'pix',
          type: 'transfer',
        ),
        isFalse,
      );
    });

    test('alvo favorecido usa entityName', () {
      final r = rule(pattern: 'joão', targetField: RuleTargetField.entity);
      expect(ruleMatches(r, description: 'joão'), isFalse);
      expect(
        ruleMatches(r, description: 'pix', entityName: 'Joao da Silva'),
        isTrue,
      );
    });
  });

  group('applyRules', () {
    test('vence a de menor prioridade; empate, a mais antiga', () {
      final rules = [
        rule(id: 'c', pattern: 'uber', categoryId: 'cat-c', priority: 2),
        rule(
          id: 'b',
          pattern: 'uber',
          categoryId: 'cat-b',
          priority: 1,
          createdAt: DateTime(2026, 2, 1),
        ),
        rule(
          id: 'a',
          pattern: 'uber',
          categoryId: 'cat-a',
          priority: 1,
          createdAt: DateTime(2026, 1, 1),
        ),
      ];

      final match = applyRules(rules, description: 'Uber');
      expect(match?.rule.id, 'a');
      expect(match?.categoryId, 'cat-a');
    });

    test('ignora regra cuja categoria não é permitida', () {
      final rules = [
        rule(id: 'a', pattern: 'uber', categoryId: 'arquivada', priority: 0),
        rule(id: 'b', pattern: 'uber', categoryId: 'ativa', priority: 1),
      ];

      final match = applyRules(
        rules,
        description: 'Uber',
        allowedCategoryIds: {'ativa'},
      );
      expect(match?.rule.id, 'b');
    });

    test('sem regra que case devolve null', () {
      expect(applyRules(const [], description: 'Uber'), isNull);
      expect(applyRules([rule(pattern: 'ifood')], description: 'Uber'), isNull);
    });

    test('devolve o favorecido da regra', () {
      final match = applyRules([
        rule(pattern: 'uber', entityId: 'ent-1'),
      ], description: 'Uber');
      expect(match?.entityId, 'ent-1');
    });
  });

  group('validateRulePattern', () {
    test('mensagens de erro', () {
      expect(
        validateRulePattern('  ', RuleMatchType.contains),
        'Informe o texto da regra.',
      );
      expect(
        validateRulePattern('(', RuleMatchType.regex),
        'Expressão regular inválida.',
      );
      expect(
        validateRulePattern(
          'a' * (kRulePatternMaxLength + 1),
          RuleMatchType.contains,
        ),
        isNotNull,
      );
      expect(validateRulePattern('(', RuleMatchType.contains), isNull);
      expect(validateRulePattern(r'uber|99', RuleMatchType.regex), isNull);
    });
  });

  group('predictCategoryWithSource com regras', () {
    final now = DateTime(2026, 6, 30);

    test('regra do usuário vence e sai com PredictionSource.rule', () {
      final prediction = predictCategoryWithSource(
        const [],
        type: TransactionType.expense,
        description: 'Uber viagem',
        now: now,
        rules: [rule(pattern: 'uber', categoryId: 'transporte')],
      );

      expect(prediction?.categoryId, 'transporte');
      expect(prediction?.source, PredictionSource.rule);
    });

    test('regra pelo favorecido usa entityName', () {
      final prediction = predictCategoryWithSource(
        const [],
        type: TransactionType.expense,
        description: 'pix',
        entityName: 'Padaria Central',
        now: now,
        rules: [
          rule(
            pattern: 'padaria',
            targetField: RuleTargetField.entity,
            categoryId: 'alimentacao',
          ),
        ],
      );

      expect(prediction?.categoryId, 'alimentacao');
    });

    test('transferência nunca recebe categoria', () {
      final prediction = predictCategoryWithSource(
        const [],
        type: TransactionType.transfer,
        description: 'Uber',
        now: now,
        rules: [rule(pattern: 'uber')],
      );

      expect(prediction, isNull);
    });
  });
}
