import 'package:bestfin/cli/tui/input_masks.dart';
import 'package:bestfin/cli/tui/term.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatação monetária', () {
    test('formata centavos com separador de milhar', () {
      expect(Term.formatMoney(0), r'R$ 0,00');
      expect(Term.formatMoney(5), r'R$ 0,05');
      expect(Term.formatMoney(5000), r'R$ 50,00');
      expect(Term.formatMoney(123456), r'R$ 1.234,56');
      expect(Term.formatMoney(100000000), r'R$ 1.000.000,00');
    });

    test('valores negativos levam o sinal antes do símbolo', () {
      expect(Term.formatMoney(-123456), r'-R$ 1.234,56');
    });

    test('sign: true só marca positivos', () {
      expect(Term.formatMoney(1000, sign: true), r'+R$ 10,00');
      expect(Term.formatMoney(0, sign: true), r'R$ 0,00');
    });
  });

  group('parseMoney', () {
    test('aceita os formatos que o usuário digita', () {
      expect(Term.parseMoney('50'), 5000);
      expect(Term.parseMoney('50,00'), 5000);
      expect(Term.parseMoney('50.00'), 5000);
      expect(Term.parseMoney('1.234,56'), 123456);
      expect(Term.parseMoney(r'R$ 1.234,56'), 123456);
      expect(Term.parseMoney(' 12,5 '), 1250);
    });

    test('recusa entrada inválida', () {
      expect(Term.parseMoney(''), isNull);
      expect(Term.parseMoney('abc'), isNull);
    });

    test('ida e volta preserva o valor', () {
      for (final cents in [1, 99, 100, 12345, 9999999]) {
        expect(Term.parseMoney(Term.formatMoney(cents)), cents);
      }
    });
  });

  group('datas', () {
    test('formata dd/MM/aaaa', () {
      expect(Term.formatDate(DateTime(2026, 1, 5)), '05/01/2026');
      expect(Term.formatDate(DateTime(2026, 12, 31)), '31/12/2026');
    });

    test('parseDate aceita separadores comuns e ano curto', () {
      expect(Term.parseDate('05/01/2026'), DateTime(2026, 1, 5));
      expect(Term.parseDate('5-1-2026'), DateTime(2026, 1, 5));
      expect(Term.parseDate('05/01/26'), DateTime(2026, 1, 5));
    });

    test('parseDate recusa datas impossíveis', () {
      expect(Term.parseDate('31/02/2026'), isNull);
      expect(Term.parseDate('32/01/2026'), isNull);
      expect(Term.parseDate('01/13/2026'), isNull);
      expect(Term.parseDate('hoje'), isNull);
    });
  });

  group('máscara de valor', () {
    test('vírgula aparece em tempo real nos centavos', () {
      expect(moneyMaskFromDigits('1'), '0,01');
      expect(moneyMaskFromDigits('12'), '0,12');
      expect(moneyMaskFromDigits('123'), '1,23');
      expect(moneyMaskFromDigits('0'), '0,00');
    });

    test('separador de milhar é sempre ponto', () {
      expect(moneyMaskFromDigits('123456'), '1.234,56');
      expect(moneyMaskFromDigits('100000000'), '1.000.000,00');
    });

    test('centavos vêm direto do buffer de dígitos', () {
      expect(moneyCentsFromDigits('1'), 1);
      expect(moneyCentsFromDigits('123456'), 123456);
      expect(moneyCentsFromDigits(''), 0);
    });

    test('backspace apaga o último dígito (divide por 10)', () {
      final digits = stripLastDigit('123456');
      expect(digits, '12345');
      expect(moneyMaskFromDigits(digits), '123,45');
      expect(stripLastDigit(''), '');
    });

    test('só dígitos entram e o limite corta o excesso', () {
      expect(appendDigit('12', '3'), '123');
      expect(appendDigit('12', ','), '12');
      expect(appendDigit('12', '.'), '12');
      expect(appendDigit('12', '-'), '12');
      expect(appendDigit('123', '4', maxLength: 3), '123');
      expect(
        appendDigit('999999999999999', '9', maxLength: 15),
        '999999999999999',
      );
    });
  });

  group('máscara de data', () {
    test('barras entram progressivamente', () {
      expect(dateMaskFromDigits('1'), '1');
      expect(dateMaskFromDigits('12'), '12');
      expect(dateMaskFromDigits('123'), '12/3');
      expect(dateMaskFromDigits('1234'), '12/34');
      expect(dateMaskFromDigits('12345'), '12/34/5');
      expect(dateMaskFromDigits('12345678'), '12/34/5678');
    });

    test('1 a 3 dígitos ainda não formam data', () {
      expect(dateFromDigits('1'), isNull);
      expect(dateFromDigits('12'), isNull);
      expect(dateFromDigits('123'), isNull);
      expect(dateFromDigits('12345'), isNull);
      expect(dateFromDigits('1234567'), isNull);
    });

    test('dd/mm usa o ano corrente', () {
      final now = DateTime(2026, 11, 8);
      expect(dateFromDigits('1007', now: now), DateTime(2026, 7, 10));
    });

    test('dd/mm/aa é lido como 20aa', () {
      final now = DateTime(2026, 11, 8);
      expect(dateFromDigits('100726', now: now), DateTime(2026, 7, 10));
    });

    test('dd/mm/aaaa é literal', () {
      expect(dateFromDigits('10072026'), DateTime(2026, 7, 10));
    });

    test('datas de calendário impossíveis são recusadas', () {
      expect(dateFromDigits('31022026'), isNull);
      expect(dateFromDigits('32012026'), isNull);
      expect(dateFromDigits('01132026'), isNull);
    });

    test('29/02 em ano bissexto é aceito', () {
      expect(dateFromDigits('29022024'), DateTime(2024, 2, 29));
      expect(dateFromDigits('29022026'), isNull);
    });
  });

  group('layout', () {
    test('visibleLength ignora escapes ANSI', () {
      expect(Term.visibleLength('abc'), 3);
      expect(Term.visibleLength('${Term.red}abc${Term.reset}'), 3);
    });

    test('pad e padLeft respeitam o comprimento visível', () {
      expect(Term.pad('ab', 5), 'ab   ');
      expect(Term.padLeft('ab', 5), '   ab');
      expect(
        Term.visibleLength(Term.pad('${Term.green}ab${Term.reset}', 5)),
        5,
      );
    });

    test('truncate corta com reticências', () {
      expect(Term.truncate('abcdef', 4), 'abc…');
      expect(Term.truncate('abc', 10), 'abc');
    });

    test('progressBar preenche proporcionalmente e satura', () {
      expect(Term.progressBar(0, cols: 4), '░░░░');
      expect(Term.progressBar(0.5, cols: 4), '██░░');
      expect(Term.progressBar(1, cols: 4), '████');
      expect(Term.progressBar(2, cols: 4), '████');
      expect(Term.progressBar(double.nan, cols: 4), '░░░░');
    });

    test('viewportFor nunca excede itens nem espaço disponível', () {
      expect(Term.viewportFor(40, 10), 10); // sobra tela: mostra tudo
      expect(Term.viewportFor(5, 10), 5); // falta tela: rola
      expect(Term.viewportFor(40, 0), 0); // lista vazia
    });

    test('viewportFor sobrevive a listas curtas e telas minúsculas', () {
      // Regressão: `clamp(3, items.length)` estourava com 1 ou 2 itens.
      expect(Term.viewportFor(40, 1), 1);
      expect(Term.viewportFor(40, 2), 2);
      expect(Term.viewportFor(0, 2), 1);
      expect(Term.viewportFor(-5, 2), 1);
    });

    test('tabela alinha colunas pelo cabeçalho e pelas linhas', () {
      final lines = Term.table(
        ['Nome', 'Valor'],
        [
          ['Mercado', '50,00'],
          ['Aluguel muito longo', '1.200,00'],
        ],
        aligns: ['l', 'r'],
      );
      expect(lines.length, 4); // cabeçalho + separador + 2 linhas
      expect(lines.first, contains('Nome'));
    });
  });
}
