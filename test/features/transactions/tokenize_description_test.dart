import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/features/transactions/domain/usecases/tokenize_description.dart';

void main() {
  group('tokenizeDescription', () {
    test('remove acentos e normaliza para minúsculas', () {
      expect(tokenizeDescription('Farmácia São João'), [
        'farmacia',
        'sao',
        'joao',
      ]);
      expect(tokenizeDescription('PÃO DE AÇÚCAR'), ['pao', 'acucar']);
    });

    test('separa por qualquer caractere não alfanumérico', () {
      expect(tokenizeDescription('Uber *Trip - 1234'), ['uber', 'trip']);
      expect(tokenizeDescription('Mercado/Posto; 24h'), ['mercado', 'posto']);
    });

    test('descarta tokens só de dígitos', () {
      expect(tokenizeDescription('1234 5678'), isEmpty);
      expect(tokenizeDescription('loja 99 centavos'), ['loja', 'centavos']);
    });

    test('descarta tokens com menos de 2 caracteres', () {
      expect(tokenizeDescription('x y z loja'), ['loja']);
    });

    test('descarta palavras vazias', () {
      expect(tokenizeDescription('Pagamento de compra na loja para o João'), [
        'loja',
        'joao',
      ]);
    });

    test('tokens mistos perdem os dígitos', () {
      expect(tokenizeDescription('Uber *Trip1234'), ['uber', 'trip']);
      expect(tokenizeDescription('nubank123'), ['nubank']);
      // Depois de remover os dígitos sobra 1 caractere: descarta.
      expect(tokenizeDescription('v2 24h'), isEmpty);
    });

    test('preserva ordem e repetições', () {
      expect(tokenizeDescription('Uber trip UBER'), ['uber', 'trip', 'uber']);
    });

    test('string vazia ou só pontuação devolve lista vazia', () {
      expect(tokenizeDescription(''), isEmpty);
      expect(tokenizeDescription('   --- *** '), isEmpty);
    });
  });
}
