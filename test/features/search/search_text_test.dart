import 'package:bestfin/core/utils/error_details.dart';
import 'package:bestfin/core/utils/text_fold.dart';
import 'package:bestfin/features/search/domain/usecases/search_matcher.dart';
import 'package:bestfin/features/transactions/domain/usecases/parse_amount_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('foldText / foldAndCollapse', () {
    test('minúsculas e sem acento', () {
      expect(foldText('SÃO João Ç'), 'sao joao c');
    });

    test('colapsa e apara espaços', () {
      expect(foldAndCollapse('  Café   da\tManhã '), 'cafe da manha');
    });
  });

  group('amountSearchCandidates', () {
    test('decimal com vírgula, ponto e prefixo R\$', () {
      expect(amountSearchCandidates('45,90'), {4590});
      expect(amountSearchCandidates('45.90'), {4590});
      expect(amountSearchCandidates('45,9'), {4590});
      expect(amountSearchCandidates('R\$ 45,90'), {4590});
    });

    test('milhar brasileiro', () {
      expect(amountSearchCandidates('1.234,56'), {123456});
      expect(amountSearchCandidates('1.234'), {123400});
    });

    test('só dígitos vale como reais e como centavos', () {
      expect(amountSearchCandidates('4590'), {459000, 4590});
    });

    test('texto não numérico, zero e número longo demais não geram valor', () {
      expect(amountSearchCandidates('mercado'), isEmpty);
      expect(amountSearchCandidates(''), isEmpty);
      expect(amountSearchCandidates('0'), isEmpty);
      expect(amountSearchCandidates('1234567890123'), isEmpty);
    });
  });

  group('searchMatches / rankByPrefix', () {
    test('todos os termos precisam aparecer, sem caixa nem acento', () {
      expect(searchMatches('cartao nu', ['Cartão Nubank']), isTrue);
      expect(searchMatches('nubank visa', ['Nubank']), isFalse);
      expect(searchMatches('nubank visa', ['Nubank', 'Visa Gold']), isTrue);
    });

    test('consulta vazia casa com tudo; sem texto alvo não casa', () {
      expect(searchMatches('  ', ['qualquer']), isTrue);
      expect(searchMatches('x', [null, '']), isFalse);
    });

    test('rankByPrefix põe primeiro o que começa com a consulta', () {
      expect(
        rankByPrefix<String>('ca', ['Mercado', 'Casa', 'Carro'], (s) => s),
        ['Casa', 'Carro', 'Mercado'],
      );
    });
  });

  group('describeErrorForUser / redactFilePaths', () {
    test('troca caminhos de arquivo por <caminho>', () {
      expect(
        redactFilePaths('open /home/u/app/bestfin.sqlite failed'),
        'open <caminho> failed',
      );
      expect(redactFilePaths('file:///tmp/x.db'), '<caminho>');
      expect(redactFilePaths(r'C:\Users\x\db.sqlite'), '<caminho>');
    });

    test('preserva referências package:', () {
      const line = '#0 main (package:bestfin/core/utils/x.dart:10:3)';
      expect(redactFilePaths(line), line);
    });

    test('descreve tipo, mensagem e pilha limitada', () {
      final text = describeErrorForUser(
        StateError('falhou em /var/lib/app/db.sqlite'),
        stackTrace: StackTrace.fromString('#0 a\n#1 b\n#2 c'),
        maxStackLines: 2,
      );

      expect(text, contains('Tipo: StateError'));
      expect(text, contains('Mensagem: Bad state: falhou em <caminho>'));
      expect(text, contains('#1 b'));
      expect(text, isNot(contains('#2 c')));
    });
  });
}
