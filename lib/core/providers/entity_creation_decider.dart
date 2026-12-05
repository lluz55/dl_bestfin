import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';

/// Decisão de criação de um favorecido/pagador quando já existe um nome
/// parecido cadastrado.
class EntityCreationDecision {
  const EntityCreationDecision.createNew() : existing = null;

  const EntityCreationDecision.useExisting(EntityRef entity)
    : existing = entity;

  /// Entidade existente escolhida pelo usuário; `null` quando a criação de uma
  /// nova entidade deve seguir.
  final EntityRef? existing;

  bool get usesExisting => existing != null;
}

/// Decide se a criação de um favorecido pode reaproveitar uma entidade
/// existente.
///
/// Função assíncrona (mas sem Flutter, banco ou I/O) para que a regra fique
/// fora do `build` e testável: devolve [EntityCreationDecision.createNew]
/// quando não existe candidato com similaridade ≥ [similarEntitySameThreshold]
/// e, quando existe, pergunta ao chamador ([confirmUseExisting]) se o usuário
/// quer usar o existente. Recusar (ou fechar o diálogo) nunca bloqueia a
/// criação — apenas segue o fluxo normal.
Future<EntityCreationDecision> decideEntityCreation({
  required String name,
  required String type,
  required List<EntityRef> entities,
  required Future<bool> Function(EntityRef candidate) confirmUseExisting,
}) async {
  final candidate = findLikelySameEntity(name, entities, type: type);
  if (candidate == null) return const EntityCreationDecision.createNew();

  final accepted = await confirmUseExisting(candidate);
  return accepted
      ? EntityCreationDecision.useExisting(candidate)
      : const EntityCreationDecision.createNew();
}
