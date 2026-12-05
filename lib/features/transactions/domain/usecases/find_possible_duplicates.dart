import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';

/// Distância máxima, em dias, entre as datas de dois lançamentos para que
/// sejam considerados possíveis duplicatas.
const int duplicateDateToleranceDays = 2;

/// Similaridade mínima entre descrições (coeficiente de Dice de trigramas,
/// item B da tarefa 83) para tratar dois lançamentos como iguais sem entidade
/// em comum.
const double duplicateDescriptionSimilarityThreshold =
    similarEntityRelatedThreshold;

/// Um lançamento existente que se parece com o candidato.
class PossibleDuplicate {
  const PossibleDuplicate({
    required this.transaction,
    required this.sameEntity,
    required this.descriptionSimilarity,
  });

  final TransactionModel transaction;

  /// `true` quando os dois lançamentos apontam para a mesma entidade
  /// (favorecido/pagador) — sinal mais forte que a semelhança de texto.
  final bool sameEntity;

  /// Similaridade de Dice entre as descrições normalizadas (0,0 a 1,0).
  final double descriptionSimilarity;

  @override
  String toString() =>
      'PossibleDuplicate(${transaction.id}, mesmaEntidade: $sameEntity, '
      'similaridade: ${descriptionSimilarity.toStringAsFixed(2)})';
}

/// Procura possíveis duplicatas de [candidate] no histórico [txs].
///
/// Critérios (todos obrigatórios):
///  - mesma conta ([TransactionModel.accountId] não nulo e igual);
///  - mesmo tipo;
///  - mesmo valor ([TransactionModel.amount]);
///  - datas a até [duplicateDateToleranceDays] dias de distância;
///  - mesma entidade **ou** similaridade de descrição ≥
///    [duplicateDescriptionSimilarityThreshold] (item B).
///
/// Nunca sugere o próprio lançamento nem pares que pertencem ao mesmo bloco
/// (`groupId`), ao mesmo plano de parcelamento (`installmentPlanId`) ou que
/// foram gerados pela mesma regra (`recurringRuleId`).
///
/// Ordenado pela data mais recente e, em empate, pelo menor `id` — a UI mostra
/// primeiro o lançamento mais próximo de agora. Função pura: não bloqueia
/// nada, apenas informa.
List<PossibleDuplicate> findPossibleDuplicates(
  TransactionModel candidate,
  List<TransactionModel> txs,
) {
  final accountId = candidate.accountId;
  if (accountId == null) return const [];

  final candidateDate = _dateOnly(candidate.date);
  final matches = <PossibleDuplicate>[];

  for (final tx in txs) {
    if (tx.id == candidate.id) continue;
    if (tx.accountId != accountId) continue;
    if (tx.type != candidate.type) continue;
    if (tx.amount != candidate.amount) continue;

    final dayDistance = _dateOnly(
      tx.date,
    ).difference(candidateDate).inDays.abs();
    if (dayDistance > duplicateDateToleranceDays) continue;

    if (_sharesGroup(candidate, tx)) continue;

    final candidateEntityId = candidate.entityId;
    final txEntityId = tx.entityId;
    final sameEntity =
        candidateEntityId != null &&
        candidateEntityId.isNotEmpty &&
        candidateEntityId == txEntityId;
    final similarity = entityNameSimilarity(
      candidate.description,
      tx.description,
    );
    if (!sameEntity && similarity < duplicateDescriptionSimilarityThreshold) {
      continue;
    }

    matches.add(
      PossibleDuplicate(
        transaction: tx,
        sameEntity: sameEntity,
        descriptionSimilarity: similarity,
      ),
    );
  }

  matches.sort((a, b) {
    final byDate = b.transaction.date.compareTo(a.transaction.date);
    if (byDate != 0) return byDate;
    return a.transaction.id.compareTo(b.transaction.id);
  });

  return matches;
}

bool _sharesGroup(TransactionModel a, TransactionModel b) {
  final groupId = a.groupId;
  if (groupId != null && groupId == b.groupId) return true;

  final installmentPlanId = a.installmentPlanId;
  if (installmentPlanId != null && installmentPlanId == b.installmentPlanId) {
    return true;
  }

  final recurringRuleId = a.recurringRuleId;
  if (recurringRuleId != null && recurringRuleId == b.recurringRuleId) {
    return true;
  }

  return false;
}

DateTime _dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}
