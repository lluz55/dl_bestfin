import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_possible_duplicates.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime(2026, 6, 10);

TransactionModel _tx({
  required String id,
  required DateTime date,
  int amount = 5000,
  String description = 'MERCADO X LTDA',
  TransactionType type = TransactionType.expense,
  String? accountId = 'acc-1',
  String? entityId,
  String? groupId,
  String? installmentPlanId,
  String? recurringRuleId,
}) {
  return TransactionModel(
    id: id,
    date: date,
    description: description,
    type: type,
    entityId: entityId,
    groupId: groupId,
    installmentPlanId: installmentPlanId,
    recurringRuleId: recurringRuleId,
    isCompleted: true,
    isConfirmed: true,
    createdAt: date,
    updatedAt: date,
    entries: accountId == null
        ? const []
        : [
            EntryModel(
              id: '$id-entry',
              transactionId: id,
              accountId: accountId,
              amount: amount,
              type: 'debit',
              createdAt: date,
            ),
          ],
  );
}

void main() {
  group('findPossibleDuplicates', () {
    test('valor, conta, tipo e data iguais com descrição parecida', () {
      final candidate = _tx(
        id: 'cand',
        date: _now,
        description: 'MERCADO X LTDA',
      );
      final existing = _tx(
        id: 'existing',
        date: _now.add(const Duration(days: 2)),
        description: 'Mercado X',
      );

      final duplicates = findPossibleDuplicates(candidate, [
        candidate,
        existing,
      ]);

      expect(duplicates, hasLength(1));
      final duplicate = duplicates.single;
      expect(duplicate.transaction.id, 'existing');
      expect(duplicate.sameEntity, isFalse);
      expect(duplicate.descriptionSimilarity, closeTo(1.0, 1e-9));
    });

    test('mesma entidade vale mesmo com descrição diferente', () {
      final candidate = _tx(
        id: 'cand',
        date: _now,
        description: 'Netflix',
        entityId: 'ent-1',
      );
      final existing = _tx(
        id: 'existing',
        date: _now.subtract(const Duration(days: 1)),
        description: 'Pagamento aleatorio',
        entityId: 'ent-1',
      );

      final duplicates = findPossibleDuplicates(candidate, [existing]);

      expect(duplicates, hasLength(1));
      expect(duplicates.single.sameEntity, isTrue);
    });

    test('ordena pela data mais recente e desempata pelo id', () {
      final candidate = _tx(id: 'cand', date: _now);
      final older = _tx(
        id: 'z-older',
        date: _now.subtract(const Duration(days: 2)),
      );
      final newer = _tx(id: 'a-newer', date: _now.add(const Duration(days: 1)));

      final duplicates = findPossibleDuplicates(candidate, [
        older,
        newer,
        candidate,
      ]);

      expect(duplicates.map((d) => d.transaction.id).toList(), [
        'a-newer',
        'z-older',
      ]);
    });

    group('exclusões', () {
      test('conta diferente', () {
        final candidate = _tx(id: 'cand', date: _now);
        final existing = _tx(id: 'existing', date: _now, accountId: 'acc-2');

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('tipo diferente', () {
        final candidate = _tx(id: 'cand', date: _now);
        final existing = _tx(
          id: 'existing',
          date: _now,
          type: TransactionType.income,
        );

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('valor diferente', () {
        final candidate = _tx(id: 'cand', date: _now);
        final existing = _tx(id: 'existing', date: _now, amount: 5001);

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('datas a mais de 2 dias', () {
        final candidate = _tx(id: 'cand', date: _now);
        final existing = _tx(
          id: 'existing',
          date: _now.add(const Duration(days: 3)),
        );

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('sem entidade em comum e descrição dissimilar', () {
        final candidate = _tx(
          id: 'cand',
          date: _now,
          description: 'Posto Shell',
        );
        final existing = _tx(
          id: 'existing',
          date: _now,
          description: 'Padaria Central',
        );

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('mesmo bloco (groupId)', () {
        final candidate = _tx(id: 'cand', date: _now, groupId: 'group-1');
        final existing = _tx(id: 'existing', date: _now, groupId: 'group-1');

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('mesmo plano de parcelamento', () {
        final candidate = _tx(
          id: 'cand',
          date: _now,
          installmentPlanId: 'plan-1',
        );
        final existing = _tx(
          id: 'existing',
          date: _now,
          installmentPlanId: 'plan-1',
        );

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('mesma regra recorrente', () {
        final candidate = _tx(
          id: 'cand',
          date: _now,
          recurringRuleId: 'rule-1',
        );
        final existing = _tx(
          id: 'existing',
          date: _now,
          recurringRuleId: 'rule-1',
        );

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('o próprio lançamento nunca é duplicata', () {
        final candidate = _tx(id: 'cand', date: _now);

        expect(findPossibleDuplicates(candidate, [candidate]), isEmpty);
      });

      test('candidato sem conta não sugere nada', () {
        final candidate = _tx(id: 'cand', date: _now, accountId: null);
        final existing = _tx(id: 'existing', date: _now, accountId: null);

        expect(findPossibleDuplicates(candidate, [existing]), isEmpty);
      });

      test('blocos diferentes não são excluídos', () {
        final candidate = _tx(id: 'cand', date: _now, groupId: 'group-1');
        final existing = _tx(id: 'existing', date: _now, groupId: 'group-2');

        expect(findPossibleDuplicates(candidate, [existing]), hasLength(1));
      });
    });
  });
}
