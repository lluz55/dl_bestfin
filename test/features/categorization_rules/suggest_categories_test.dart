import 'package:bestfin/features/categorization_rules/domain/usecases/suggest_categories.dart';
import 'package:flutter_test/flutter_test.dart';

CategorizedDescription h(
  String d,
  String cat,
  int n, {
  String type = 'expense',
}) => CategorizedDescription(
  description: d,
  categoryId: cat,
  type: type,
  count: n,
);

void main() {
  group('descriptionKey', () {
    test('remove acentos, números e pontuação', () {
      expect(descriptionKey('Pão de Açúcar *1234 - 05/10'), 'pao de acucar');
    });
  });

  group('suggestCategoryIds', () {
    final history = [
      h('UBER *TRIP 123', 'transporte', 10),
      h('Uber Eats', 'alimentacao', 4),
      h('Mercado Extra', 'mercado', 6),
      h('Salário', 'salario', 3, type: 'income'),
    ];

    test('descrição igual vem primeiro', () {
      final ids = suggestCategoryIds(
        history,
        description: 'uber trip 999',
        type: 'expense',
      );
      expect(ids.first, 'transporte');
      expect(ids, contains('alimentacao'));
    });

    test('casa por prefixo enquanto digita', () {
      expect(
        suggestCategoryIds(history, description: 'merc', type: 'expense'),
        ['mercado'],
      );
    });

    test('respeita tipo e categorias permitidas', () {
      expect(
        suggestCategoryIds(history, description: 'salario', type: 'expense'),
        isEmpty,
      );
      expect(
        suggestCategoryIds(
          history,
          description: 'uber',
          type: 'expense',
          allowedCategoryIds: {'alimentacao'},
        ),
        ['alimentacao'],
      );
    });
  });

  group('suggestRules', () {
    test('sugere padrão recorrente e dominante', () {
      final out = suggestRules([
        h('NETFLIX.COM 01', 'streaming', 2),
        h('NETFLIX.COM 02', 'streaming', 2),
        h('Padaria', 'alimentacao', 1),
      ], const []);
      expect(out, hasLength(1));
      expect(out.single.pattern, 'netflix');
      expect(out.single.categoryId, 'streaming');
      expect(out.single.count, 4);
    });

    test('ignora padrão sem categoria dominante', () {
      final out = suggestRules([
        h('Loja X', 'a', 2),
        h('Loja X', 'b', 2),
      ], const []);
      expect(out, isEmpty);
    });
  });
}
