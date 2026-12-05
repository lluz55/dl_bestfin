import 'package:bestfin/features/pdf_import/data/ocr/tesseract_text_recognizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const header =
      'level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext';

  test('parseTsv agrupa palavras em linhas e ordena por posição', () {
    final tsv = [
      header,
      '4\t1\t1\t1\t2\t0\t10\t60\t200\t20\t-1\t',
      '5\t1\t1\t1\t2\t1\t10\t60\t80\t20\t90\tR\$',
      '5\t1\t1\t1\t2\t2\t100\t60\t110\t20\t91\t150,00',
      '5\t1\t1\t1\t1\t1\t10\t10\t90\t20\t95\tValor',
      '5\t1\t1\t1\t1\t2\t5\t10\t10\t20\t-1\t ',
    ].join('\n');

    final doc = TesseractTextRecognizer.parseTsv(tsv);

    expect(doc.lines.map((l) => l.text), ['Valor', 'R\$ 150,00']);
    expect(doc.lines[1].left, 10);
    expect(doc.lines[1].width, 200);
  });

  test('sem binário, isAvailable é false', () {
    expect(
      TesseractTextRecognizer(executable: null).isAvailable,
      TesseractTextRecognizer.findExecutable() != null,
    );
    expect(
      TesseractTextRecognizer.findExecutable(
        environment: {'BESTFIN_TESSERACT': '/nao/existe'},
      ),
      isNull,
    );
  });
}
