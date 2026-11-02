import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/domain/usecases/sort_priorities.dart';

PriorityModel _priority({
  required String id,
  int priority = 3,
  int sortOrder = 0,
  DateTime? targetDate,
  int? value,
}) {
  return PriorityModel(
    id: id,
    name: id,
    priority: priority,
    sortOrder: sortOrder,
    targetDate: targetDate,
    estimatedMinInCents: value,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('sortPriorities — prioridade', () {
    test('ordena por nível e desempata por sortOrder', () {
      final items = [
        _priority(id: 'b', priority: 2, sortOrder: 1),
        _priority(id: 'a', priority: 1, sortOrder: 5),
        _priority(id: 'c', priority: 2, sortOrder: 0),
      ];

      final sorted = sortPriorities(items, PrioritySort.priority);

      expect(sorted.map((p) => p.id), ['a', 'c', 'b']);
    });
  });

  group('sortPriorities — data', () {
    test('ascendente mantém nulos no fim', () {
      final items = [
        _priority(id: 'none'),
        _priority(id: 'late', targetDate: DateTime(2026, 8, 1)),
        _priority(id: 'early', targetDate: DateTime(2026, 2, 1)),
      ];

      final sorted = sortPriorities(items, PrioritySort.targetDate);

      expect(sorted.map((p) => p.id), ['early', 'late', 'none']);
    });

    test('descendente mantém nulos no fim', () {
      final items = [
        _priority(id: 'none'),
        _priority(id: 'late', targetDate: DateTime(2026, 8, 1)),
        _priority(id: 'early', targetDate: DateTime(2026, 2, 1)),
      ];

      final sorted = sortPriorities(
        items,
        PrioritySort.targetDate,
        descending: true,
      );

      expect(sorted.map((p) => p.id), ['late', 'early', 'none']);
    });
  });

  group('sortPriorities — valor', () {
    test('ascendente e descendente com nulos no fim', () {
      final items = [
        _priority(id: 'none'),
        _priority(id: 'high', value: 50000),
        _priority(id: 'low', value: 10000),
      ];

      expect(
        sortPriorities(items, PrioritySort.estimatedValue).map((p) => p.id),
        ['low', 'high', 'none'],
      );
      expect(
        sortPriorities(
          items,
          PrioritySort.estimatedValue,
          descending: true,
        ).map((p) => p.id),
        ['high', 'low', 'none'],
      );
    });
  });
}
