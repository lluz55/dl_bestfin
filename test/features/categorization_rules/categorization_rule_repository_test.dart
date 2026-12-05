import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CategorizationRuleRepositoryImpl repository;
  late String categoryId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = CategorizationRuleRepositoryImpl(db);
    categoryId = (await db.select(db.categories).get()).first.id;
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> create(String pattern) {
    return repository.createRule(
      pattern: pattern,
      matchType: RuleMatchType.contains,
      targetField: RuleTargetField.description,
      categoryId: categoryId,
    );
  }

  test('novas regras entram no fim da fila de prioridade', () async {
    await create('uber');
    await create('ifood');
    await create('netflix');

    final rules = await repository.getRules();
    expect(rules.map((r) => r.pattern), ['uber', 'ifood', 'netflix']);
    expect(rules.map((r) => r.priority), [0, 1, 2]);
    expect(rules.every((r) => r.isActive), isTrue);
  });

  test('reorder regrava a ordem de avaliação', () async {
    final a = await create('uber');
    final b = await create('ifood');
    final c = await create('netflix');

    await repository.reorder([c, a, b]);

    final rules = await repository.getRules();
    expect(rules.map((r) => r.id), [c, a, b]);
  });

  test('setActive, updateRule e deleteRule', () async {
    final id = await create('uber');

    await repository.setActive(id, false);
    var rule = (await repository.getRules()).single;
    expect(rule.isActive, isFalse);

    await repository.updateRule(
      rule.copyWith(pattern: 'uber trip', matchType: RuleMatchType.startsWith),
    );
    rule = (await repository.getRules()).single;
    expect(rule.pattern, 'uber trip');
    expect(rule.matchType, RuleMatchType.startsWith);

    await repository.deleteRule(id);
    expect(await repository.getRules(), isEmpty);
  });

  test('padrão inválido é rejeitado sem gravar', () async {
    await expectLater(
      repository.createRule(
        pattern: '(',
        matchType: RuleMatchType.regex,
        targetField: RuleTargetField.description,
        categoryId: categoryId,
      ),
      throwsArgumentError,
    );
    await expectLater(create('   '), throwsArgumentError);
    expect(await repository.getRules(), isEmpty);
  });
}
