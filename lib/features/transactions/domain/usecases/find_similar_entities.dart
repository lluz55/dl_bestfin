import 'package:bestfin/features/transactions/domain/usecases/tokenize_description.dart';

/// Similaridade a partir da qual duas entidades são consideradas
/// **provavelmente a mesma** ("MERCADO X LTDA" × "Mercado X").
///
/// A partir deste limiar a UI oferece usar a entidade já cadastrada em vez de
/// criar uma nova (e a importação de comprovantes pré-seleciona o favorecido).
const double similarEntitySameThreshold = 0.85;

/// Similaridade a partir da qual duas entidades são consideradas apenas
/// **parecidas** (0,70–0,85). Abaixo deste limiar a semelhança é ignorada —
/// silêncio é melhor que um palpite ruim.
const double similarEntityRelatedThreshold = 0.70;

/// Nível de semelhança entre um nome digitado e uma entidade já cadastrada.
enum EntityMatchLevel {
  /// ≥ [similarEntitySameThreshold]: provavelmente o mesmo favorecido.
  same,

  /// Entre [similarEntityRelatedThreshold] e [similarEntitySameThreshold]:
  /// parecido, mas não o suficiente para oferecer a substituição.
  related,
}

/// Referência mínima a um favorecido/pagador que a UI e a importação têm.
///
/// O domínio não conhece a classe Drift `Entity` (que vive em
/// `lib/core/database/tables/entities.dart`); quem vem do banco converte para
/// este tipo (ver `entity_resolution_provider.dart`). Manter o domínio puro é
/// o que permite testar a similaridade sem Flutter nem banco.
class EntityRef {
  const EntityRef({required this.id, required this.name, required this.type});

  final String id;
  final String name;

  /// `payee` (favorecido) ou `payer` (pagador). Só comparamos nomes do mesmo
  /// tipo: um pagador "Mercado X" nunca casa com um favorecido "Mercado X".
  final String type;

  @override
  String toString() => 'EntityRef(id: $id, name: $name, type: $type)';

  @override
  bool operator ==(Object other) =>
      other is EntityRef &&
      other.id == id &&
      other.name == name &&
      other.type == type;

  @override
  int get hashCode => Object.hash(id, name, type);
}

/// Uma entidade candidata e o quanto o nome dela se parece com o consultado.
class SimilarEntity {
  const SimilarEntity({required this.entity, required this.similarity});

  final EntityRef entity;

  /// Coeficiente de Dice entre 0,0 e 1,0; 1,0 para nomes idênticos após a
  /// normalização.
  final double similarity;

  EntityMatchLevel get level => similarity >= similarEntitySameThreshold
      ? EntityMatchLevel.same
      : EntityMatchLevel.related;

  @override
  String toString() =>
      'SimilarEntity(${entity.name}, ${similarity.toStringAsFixed(2)})';
}

/// Forma normalizada de um nome de favorecido/pagador.
///
/// Usa [tokenizeDescription] (minúsculas, sem acentos, sem dígitos, sem
/// palavras vazias como "ltda"), ordena os tokens alfabeticamente e junta com
/// um espaço simples. Assim "MERCADO X LTDA", "Mercado X" e "mercado x " viram
/// todos `mercado`, e "Extra Supermercado" e "Supermercado Extra" também se
/// tornam iguais.
///
/// Nome vazio ou composto só de palavras vazias/pontuação devolve `''` — nesse
/// caso não há candidato (ver [findSimilarEntities]).
String normalizeEntityName(String name) {
  final tokens = tokenizeDescription(name)..sort();
  return tokens.join(' ');
}

/// Coeficiente de Dice sobre trigramas de caracteres das formas normalizadas.
///
/// Devolve 1,0 quando os nomes normalizados são iguais; caso contrário
/// `2 × |trigramas em comum| / (|A| + |B|)`, com trigramas contados como
/// multiconjunto. Os nomes são preenchidos com um espaço em cada ponta antes
/// de extrair os trigramas, o que dá gramas úteis para nomes curtos
/// ("ab" → " ab", "ab ").
double entityNameSimilarity(String a, String b) {
  final normalizedA = normalizeEntityName(a);
  final normalizedB = normalizeEntityName(b);
  if (normalizedA.isEmpty || normalizedB.isEmpty) return 0.0;
  if (normalizedA == normalizedB) return 1.0;
  return _diceOfNormalized(normalizedA, normalizedB);
}

/// Entidades já cadastradas parecidas com [name], da mais parecida para a
/// menos parecida.
///
/// Só devolve candidatos com similaridade ≥ [similarEntityRelatedThreshold];
/// abaixo disso a semelhança é ignorada ([EntityMatchLevel.related] ou
/// [EntityMatchLevel.same] para o que sobra).
///
/// [type], quando informado, restringe a comparação a entidades daquele tipo
/// (`payee`/`payer`) — nunca casar um pagador com um favorecido. Sem [type],
/// assume-se que [entities] já é a lista de um único tipo.
///
/// Determinístico: empates de similaridade são resolvidos pelo menor [EntityRef.id]
/// (ordem lexicográfica), nunca pela ordem de iteração.
List<SimilarEntity> findSimilarEntities(
  String name,
  List<EntityRef> entities, {
  String? type,
}) {
  final normalized = normalizeEntityName(name);
  if (normalized.isEmpty) return const [];

  final matches = <SimilarEntity>[];
  for (final entity in entities) {
    if (type != null && entity.type != type) continue;

    final normalizedEntity = normalizeEntityName(entity.name);
    if (normalizedEntity.isEmpty) continue;

    final similarity = normalized == normalizedEntity
        ? 1.0
        : _diceOfNormalized(normalized, normalizedEntity);
    if (similarity < similarEntityRelatedThreshold) continue;

    matches.add(SimilarEntity(entity: entity, similarity: similarity));
  }

  matches.sort((a, b) {
    final bySimilarity = b.similarity.compareTo(a.similarity);
    if (bySimilarity != 0) return bySimilarity;
    return a.entity.id.compareTo(b.entity.id);
  });

  return matches;
}

/// Melhor candidato com similaridade ≥ [similarEntitySameThreshold], ou `null`.
///
/// É o ponto de decisão dos usos da tarefa: oferecer a entidade existente ao
/// criar um favorecido e pré-selecionar o favorecido lido de um comprovante.
EntityRef? findLikelySameEntity(
  String name,
  List<EntityRef> entities, {
  String? type,
}) {
  final matches = findSimilarEntities(name, entities, type: type);
  if (matches.isEmpty) return null;
  final best = matches.first;
  return best.similarity >= similarEntitySameThreshold ? best.entity : null;
}

Map<String, int> _trigrams(String value) {
  final padded = ' $value ';
  final grams = <String, int>{};
  for (var i = 0; i + 3 <= padded.length; i++) {
    final gram = padded.substring(i, i + 3);
    grams[gram] = (grams[gram] ?? 0) + 1;
  }
  return grams;
}

double _diceOfNormalized(String normalizedA, String normalizedB) {
  final gramsA = _trigrams(normalizedA);
  final gramsB = _trigrams(normalizedB);

  var totalA = 0;
  var totalB = 0;
  var common = 0;
  for (final count in gramsA.values) {
    totalA += count;
  }
  for (final entry in gramsB.entries) {
    totalB += entry.value;
    final other = gramsA[entry.key];
    if (other != null) {
      common += other < entry.value ? other : entry.value;
    }
  }
  if (totalA == 0 || totalB == 0) return 0.0;
  return (2 * common) / (totalA + totalB);
}
