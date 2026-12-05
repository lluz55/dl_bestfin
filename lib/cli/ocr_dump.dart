import 'dart:convert';
import 'dart:io';

import 'package:bestfin/features/pdf_import/data/ocr/tesseract_text_recognizer.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';

/// `bestfin debug ocr-dump` — ferramenta de captura do corpus de comprovantes
/// (tarefa 82, §12): roda o OCR numa imagem e grava o `RecognizedDocument`
/// em JSON, no formato das fixtures de `test/features/pdf_import/fixtures/`.
///
/// Com `--expected`, grava também um `<nome>.expected.json` pré-preenchido com
/// o que o extrator leu — o ponto de partida para corrigir à mão.
///
/// O conteúdo é do comprovante: **anonimize antes de versionar**. Nada é
/// enviado para fora da máquina.
Future<int> runOcrDump(List<String> args, {TextRecognizer? recognizer}) async {
  String? input;
  String? outDir;
  var writeExpected = false;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--out' && i + 1 < args.length) {
      outDir = args[++i];
    } else if (arg.startsWith('--out=')) {
      outDir = arg.substring(6);
    } else if (arg == '--expected') {
      writeExpected = true;
    } else if (arg.startsWith('-')) {
      stderr.writeln('debug ocr-dump: opção desconhecida: $arg');
      return 2;
    } else if (input == null) {
      input = arg;
    } else {
      stderr.writeln('debug ocr-dump: informe uma imagem por vez.');
      return 2;
    }
  }
  if (input == null) {
    stderr.writeln(
      'Uso: bestfin debug ocr-dump <imagem> [--out <pasta>] '
      '[--expected]',
    );
    return 2;
  }

  final file = File(input);
  if (!file.existsSync()) {
    stderr.writeln('Arquivo não encontrado: $input');
    return 1;
  }
  final engine = recognizer ?? TesseractTextRecognizer();
  if (!engine.isAvailable) {
    stderr.writeln(
      'OCR indisponível: instale o tesseract (idioma por) ou defina '
      'BESTFIN_TESSERACT.',
    );
    return 1;
  }

  final RecognizedDocument document;
  try {
    document = await engine.recognizeFile(file.path);
  } on OcrException catch (e) {
    stderr.writeln('Falha no OCR: ${e.message}');
    return 1;
  }

  const encoder = JsonEncoder.withIndent('  ');
  final name = _baseName(file.path);
  final docJson = encoder.convert(document.toJson());

  if (outDir == null) {
    stdout.writeln(docJson);
  } else {
    final dir = Directory(outDir)..createSync(recursive: true);
    File('${dir.path}/$name.json').writeAsStringSync('$docJson\n');
    stderr.writeln('Gravado: ${dir.path}/$name.json');
  }

  if (writeExpected) {
    final extracted = const ReceiptExtractor().extract(document);
    final expectedJson = encoder.convert(expectedFromExtraction(extracted));
    if (outDir == null) {
      stdout.writeln(expectedJson);
    } else {
      File('$outDir/$name.expected.json').writeAsStringSync('$expectedJson\n');
      stderr.writeln('Gravado: $outDir/$name.expected.json (revise à mão)');
    }
  }

  stderr.writeln(
    '${document.lines.length} linha(s). Anonimize nomes, CPF/CNPJ, chaves, '
    'agência, conta e IDs antes de versionar.',
  );
  return 0;
}

/// Campos do `expected.json` do corpus a partir do que o extrator leu.
/// Campos não lidos ficam `null`.
Map<String, Object?> expectedFromExtraction(PdfParsedTransaction? tx) {
  if (tx == null) {
    return const {
      'amountCents': null,
      'date': null,
      'type': null,
      'counterparty': null,
      'receiptId': null,
    };
  }
  final date = tx.date;
  return {
    'amountCents': tx.amountCents > 0 ? tx.amountCents : null,
    'date':
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}',
    'type': tx.type,
    'counterparty': tx.counterparty,
    'receiptId': tx.receiptId,
  };
}

String _baseName(String path) {
  final segments = path.split(Platform.pathSeparator);
  final file = segments.isEmpty ? path : segments.last;
  final dot = file.lastIndexOf('.');
  return dot <= 0 ? file : file.substring(0, dot);
}
