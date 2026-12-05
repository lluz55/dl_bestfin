import 'dart:convert';
import 'dart:io';

import 'package:bestfin/cli/ocr_dump.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRecognizer implements TextRecognizer {
  _FakeRecognizer({this.available = true});

  final bool available;

  @override
  bool get isAvailable => available;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async =>
      const RecognizedDocument(
        lines: [
          RecognizedLine(
            text: 'Comprovante de Pix',
            top: 0,
            left: 0,
            width: 200,
            height: 20,
          ),
          RecognizedLine(
            text: 'Valor: R\$ 25,90',
            top: 30,
            left: 0,
            width: 200,
            height: 20,
          ),
        ],
      );

  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory tmp;
  late File image;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ocr_dump_test');
    image = File('${tmp.path}/pix.png')..writeAsBytesSync([1, 2, 3]);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('grava o documento e o expected pré-preenchido', () async {
    final out = '${tmp.path}/corpus';
    final code = await runOcrDump([
      image.path,
      '--out',
      out,
      '--expected',
    ], recognizer: _FakeRecognizer());
    expect(code, 0);

    final doc = RecognizedDocument.fromJson(
      jsonDecode(File('$out/pix.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    expect(doc.lines, hasLength(2));

    final expected =
        jsonDecode(File('$out/pix.expected.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(expected.keys, containsAll(['amountCents', 'date', 'type']));
    expect(expected['amountCents'], 2590);
  });

  test('sem motor ou sem arquivo devolve erro', () async {
    expect(
      await runOcrDump([
        image.path,
      ], recognizer: _FakeRecognizer(available: false)),
      1,
    );
    expect(
      await runOcrDump([
        '${tmp.path}/nao-existe.png',
      ], recognizer: _FakeRecognizer()),
      1,
    );
    expect(await runOcrDump(const [], recognizer: _FakeRecognizer()), 2);
  });
}
