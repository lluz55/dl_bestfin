import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';
import 'package:flutter_test/flutter_test.dart';

EntityRef _entity(String id, String name, {String type = 'payee'}) {
  return EntityRef(id: id, name: name, type: type);
}

void main() {
  group('normalizeEntityName', () {
    test('reordena tokens, remove palavras vazias e acentos', () {
      expect(normalizeEntityName('MERCADO X LTDA'), 'mercado');
      expect(normalizeEntityName('Mercado X'), 'mercado');
      expect(normalizeEntityName('mercado x '), 'mercado');
      expect(normalizeEntityName('Farmácia São João'), 'farmacia joao sao');
      expect(
        normalizeEntityName('Extra Supermercado'),
        normalizeEntityName('Supermercado Extra'),
      );
    });

    test('nome vazio ou só palavras vazias normaliza para string vazia', () {
      expect(normalizeEntityName(''), '');
      expect(normalizeEntityName('   --- *** '), '');
      expect(normalizeEntityName('PIX LTDA'), '');
    });
  });

  group('entityNameSimilarity', () {
    test('nome idêntico após normalização vale 1,0', () {
      expect(
        entityNameSimilarity('MERCADO X LTDA', 'mercado x '),
        closeTo(1.0, 1e-9),
      );
      expect(
        entityNameSimilarity('João Silva', 'Joao da Silva'),
        closeTo(1.0, 1e-9),
      );
    });

    test('nomes parecidos usam Dice de trigramas', () {
      expect(
        entityNameSimilarity('Supermercado Extra', 'Supermercado'),
        closeTo(0.80, 1e-9),
      );
      expect(
        entityNameSimilarity('Farmácia São João', 'Farmacia Joao'),
        closeTo(0.8667, 0.001),
      );
      expect(entityNameSimilarity('Padaria', 'Posto'), 0.0);
    });

    test('nome vazio nunca é parecido', () {
      expect(entityNameSimilarity('', 'Mercado X'), 0.0);
      expect(entityNameSimilarity('Mercado X', '---'), 0.0);
    });
  });

  group('findSimilarEntities', () {
    test('os três exemplos do §5.B casam com similaridade 1,0', () {
      final entities = [
        _entity('e1', 'MERCADO X LTDA'),
        _entity('e2', 'Mercado X'),
        _entity('e3', 'mercado x '),
      ];

      for (final name in ['MERCADO X LTDA', 'Mercado X', 'mercado x ']) {
        final matches = findSimilarEntities(name, entities);

        expect(matches, hasLength(3), reason: 'consulta: $name');
        expect(matches.every((m) => m.similarity == 1.0), isTrue);
        expect(matches.every((m) => m.level == EntityMatchLevel.same), isTrue);
      }
    });

    test('limiares: ≥ 0,85 é "provavelmente o mesmo"', () {
      expect(similarEntitySameThreshold, 0.85);
      expect(similarEntityRelatedThreshold, 0.70);

      final entities = [_entity('e1', 'Farmacia Joao')];
      final matches = findSimilarEntities('Farmácia São João', entities);

      expect(matches, hasLength(1));
      expect(matches.single.similarity, closeTo(0.8667, 0.001));
      expect(matches.single.level, EntityMatchLevel.same);
      expect(findLikelySameEntity('Farmácia São João', entities)?.id, 'e1');
    });

    test('limiares: 0,70–0,85 fica "parecido" e não é oferecido', () {
      final entities = [_entity('e1', 'Supermercado')];
      final matches = findSimilarEntities('Supermercado Extra', entities);

      expect(matches, hasLength(1));
      expect(matches.single.similarity, closeTo(0.80, 1e-9));
      expect(matches.single.level, EntityMatchLevel.related);
      expect(findLikelySameEntity('Supermercado Extra', entities), isNull);
    });

    test('abaixo de 0,70 é ignorado', () {
      final entities = [
        _entity('e1', 'Posto Shell'),
        _entity('e2', 'Uber Trip'),
      ];

      expect(findSimilarEntities('Posto Ipiranga', entities), isEmpty);
      expect(findSimilarEntities('Uber', entities), isEmpty);
      expect(findLikelySameEntity('Uber', entities), isNull);
    });

    test('tipos diferentes não casam', () {
      final entities = [
        _entity('p1', 'Mercado X', type: 'payer'),
        _entity('p2', 'Padaria Central', type: 'payee'),
      ];

      expect(
        findSimilarEntities('MERCADO X', entities, type: 'payee'),
        isEmpty,
      );
      expect(
        findLikelySameEntity('MERCADO X', entities, type: 'payee'),
        isNull,
      );

      final asPayer = findSimilarEntities('MERCADO X', entities, type: 'payer');
      expect(asPayer, hasLength(1));
      expect(asPayer.single.entity.id, 'p1');
    });

    test('ordena por similaridade e desempata pelo menor id', () {
      final entities = [
        _entity('z', 'mercado x'),
        _entity('a', 'MERCADO X LTDA'),
        _entity('b', 'Padaria Ouro'),
      ];

      final matches = findSimilarEntities('Mercado X', entities);

      expect(matches.map((m) => m.entity.id).toList(), ['a', 'z']);
      expect(matches.every((m) => m.similarity == 1.0), isTrue);
    });

    test('ordena do mais parecido para o menos parecido', () {
      final entities = [
        _entity('parcial', 'Padaria Ouro'),
        _entity('exato', 'Padaria Pão de Ouro Ltda'),
      ];

      final matches = findSimilarEntities('Padaria Pao de Ouro', entities);

      expect(matches.map((m) => m.entity.id).toList(), ['exato', 'parcial']);
      expect(matches.first.similarity, 1.0);
      expect(matches.last.similarity, lessThan(1.0));
    });

    test('nome vazio não casa com nada', () {
      final entities = [_entity('e1', 'Mercado X')];

      expect(findSimilarEntities('', entities), isEmpty);
      expect(findSimilarEntities('   --- *** ', entities), isEmpty);
      expect(findLikelySameEntity('', entities), isNull);
    });

    test('entidade cujo nome normaliza para vazio é ignorada', () {
      final entities = [_entity('pix', 'PIX'), _entity('e1', 'Mercado X')];

      final matches = findSimilarEntities('Mercado X', entities);

      expect(matches, hasLength(1));
      expect(matches.single.entity.id, 'e1');
    });
  });
}
