import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';

PriorityModel _priority({
  String id = 'p1',
  String? estimatedMin,
  String? estimatedMax,
  DateTime? targetDate,
  PriorityStatus status = PriorityStatus.planned,
}) {
  return PriorityModel(
    id: id,
    name: id,
    estimatedMinInCents: estimatedMin == null ? null : int.parse(estimatedMin),
    estimatedMaxInCents: estimatedMax == null ? null : int.parse(estimatedMax),
    targetDate: targetDate,
    status: status,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('PriorityModel.suggestHorizon', () {
    final now = DateTime(2026, 1, 15);

    test('até 3 meses → curto', () {
      expect(
        PriorityModel.suggestHorizon(DateTime(2026, 3, 1), now: now),
        PriorityHorizon.short,
      );
      expect(
        PriorityModel.suggestHorizon(DateTime(2026, 4, 15), now: now),
        PriorityHorizon.short,
      );
    });

    test('3 a 12 meses → médio', () {
      expect(
        PriorityModel.suggestHorizon(DateTime(2026, 5, 1), now: now),
        PriorityHorizon.medium,
      );
      expect(
        PriorityModel.suggestHorizon(DateTime(2027, 1, 1), now: now),
        PriorityHorizon.medium,
      );
    });

    test('mais de 12 meses → longo', () {
      expect(
        PriorityModel.suggestHorizon(DateTime(2027, 2, 1), now: now),
        PriorityHorizon.long,
      );
    });
  });

  group('valor estimado', () {
    test('média da faixa é arredondada', () {
      final p = _priority(estimatedMin: '1000', estimatedMax: '1051');
      expect(p.estimatedMidpointInCents, 1026);
    });

    test('apenas mínimo ou apenas máximo', () {
      expect(_priority(estimatedMin: '500').valueForSorting, 500);
      expect(_priority(estimatedMax: '900').valueForSorting, 900);
    });

    test('sem faixa → null', () {
      final p = _priority();
      expect(p.hasEstimatedValue, isFalse);
      expect(p.valueForSorting, isNull);
    });
  });

  group('prazos', () {
    final now = DateTime(2026, 1, 15, 22, 30);

    test('dias restantes usam apenas a data', () {
      final p = _priority(targetDate: DateTime(2026, 1, 20));
      expect(p.daysUntilTarget(now: now), 5);
      expect(p.isOverdue(now: now), isFalse);
    });

    test('data passada marca atraso apenas quando planejada', () {
      final planned = _priority(targetDate: DateTime(2026, 1, 10));
      expect(planned.isOverdue(now: now), isTrue);

      final purchased = _priority(
        targetDate: DateTime(2026, 1, 10),
        status: PriorityStatus.purchased,
      );
      expect(purchased.isOverdue(now: now), isFalse);
    });
  });

  group('fromString', () {
    test('valores desconhecidos caem no padrão', () {
      expect(PriorityHorizon.fromString('nope'), PriorityHorizon.medium);
      expect(PriorityStatus.fromString(null), PriorityStatus.planned);
      expect(PrioritySort.fromString('nope'), PrioritySort.priority);
    });
  });
}
