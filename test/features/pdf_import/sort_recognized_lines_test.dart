import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/recognized_line_sorter.dart';
import 'package:flutter_test/flutter_test.dart';

RecognizedLine line({
  required String text,
  required double top,
  double left = 0,
  double width = 100,
  double height = 20,
}) {
  return RecognizedLine(
    text: text,
    top: top,
    left: left,
    width: width,
    height: height,
  );
}

List<String> textsOf(List<RecognizedLine> lines) =>
    lines.map((line) => line.text).toList();

void main() {
  group('sortRecognizedLines', () {
    test(
      'ordena por top quando as linhas estão em linhas visuais distintas',
      () {
        final sorted = sortRecognizedLines([
          line(text: 'terceira', top: 200),
          line(text: 'primeira', top: 100),
          line(text: 'segunda', top: 150),
        ]);

        expect(textsOf(sorted), ['primeira', 'segunda', 'terceira']);
      },
    );

    test('mesma linha visual é ordenada por left', () {
      final sorted = sortRecognizedLines([
        line(text: 'valor', top: 100, left: 300),
        line(text: 'R\$', top: 104, left: 20),
      ]);

      expect(textsOf(sorted), ['R\$', 'valor']);
    });

    test(
      'tolerância é metade da altura: diferença menor que a metade agrupa',
      () {
        // height 20 → tolerância 10; diferença 8 ainda é "mesma linha".
        final sorted = sortRecognizedLines([
          line(text: 'direita', top: 108, left: 200),
          line(text: 'esquerda', top: 100, left: 10),
        ]);

        expect(textsOf(sorted), ['esquerda', 'direita']);
      },
    );

    test('tolerância é metade da altura: diferença maior separa em linhas', () {
      // height 20 → tolerância 10; diferença 11 já é outra linha.
      final sorted = sortRecognizedLines([
        line(text: 'depois', top: 111, left: 10),
        line(text: 'antes', top: 100, left: 500),
      ]);

      expect(textsOf(sorted), ['antes', 'depois']);
    });

    test('linha mais alta aumenta a tolerância de meia altura', () {
      // height 40 → tolerância 20; diferença 18 ainda agrupa.
      final sorted = sortRecognizedLines([
        line(text: 'direita', top: 118, left: 400, height: 40),
        line(text: 'esquerda', top: 100, left: 10, height: 40),
      ]);

      expect(textsOf(sorted), ['esquerda', 'direita']);
    });

    test('ordem é estável para geometria idêntica', () {
      final sorted = sortRecognizedLines([
        line(text: 'primeira', top: 100, left: 50),
        line(text: 'segunda', top: 100, left: 50),
        line(text: 'terceira', top: 100, left: 50),
      ]);

      expect(textsOf(sorted), ['primeira', 'segunda', 'terceira']);
    });

    test('agrupa várias linhas da mesma linha visual e depois desce', () {
      final sorted = sortRecognizedLines([
        line(text: 'baixo', top: 140, left: 5),
        line(text: 'meio', top: 103, left: 150),
        line(text: 'inicio', top: 100, left: 10),
        line(text: 'topo', top: 20, left: 900),
      ]);

      expect(textsOf(sorted), ['topo', 'inicio', 'meio', 'baixo']);
    });

    test('preserva geometria e não altera a lista de entrada', () {
      final original = [
        line(text: 'b', top: 120, left: 20, width: 30, height: 10),
        line(text: 'a', top: 100, left: 10, width: 40, height: 20),
      ];

      final sorted = sortRecognizedLines(original);

      expect(textsOf(original), ['b', 'a']);
      expect(textsOf(sorted), ['a', 'b']);
      expect(sorted.first.left, 10);
      expect(sorted.first.width, 40);
      expect(sorted.first.height, 20);
      expect(sorted.last.top, 120);
    });

    test('lista vazia e lista de um item', () {
      expect(sortRecognizedLines(const []), isEmpty);
      expect(textsOf(sortRecognizedLines([line(text: 'único', top: 10)])), [
        'único',
      ]);
    });
  });
}
