import 'package:bestfin/core/database/app_database.dart' as db;
import 'package:bestfin/core/database/daos/entities_dao.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Converte a linha Drift de entidade no tipo de domínio usado pela
/// similaridade de nomes (`find_similar_entities.dart`).
extension EntityRefFromDb on db.Entity {
  EntityRef toEntityRef() => EntityRef(id: id, name: name, type: type);
}

/// Resolve o nome de um favorecido/pagador externo (ex.: `counterparty` lido de
/// um comprovante pela tarefa 82) para uma entidade já cadastrada.
///
/// Devolve apenas candidatos **provavelmente o mesmo** (similaridade
/// ≥ [similarEntitySameThreshold]); abaixo disso devolve `null` e o chamador
/// mostra só o nome lido. Nada é criado, alterado ou fundido.
class CounterpartyResolver {
  const CounterpartyResolver(this._entitiesDao);

  final EntitiesDao _entitiesDao;

  Future<EntityRef?> resolveCounterparty(String name, {String? type}) async {
    if (name.trim().isEmpty) return null;
    final entities = await _entitiesDao.getAllEntities();
    return findLikelySameEntity(
      name,
      entities.map((entity) => entity.toEntityRef()).toList(growable: false),
      type: type,
    );
  }
}

final counterpartyResolverProvider = Provider<CounterpartyResolver>((ref) {
  return CounterpartyResolver(ref.watch(databaseProvider).entitiesDao);
});
