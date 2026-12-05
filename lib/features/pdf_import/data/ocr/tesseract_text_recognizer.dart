import 'dart:convert';
import 'dart:io';

import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/recognized_line_sorter.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';

/// Motor de OCR do Linux: chama o binário `tesseract` (com o idioma `por`),
/// 100% local. Nenhuma dependência nativa entra no app; o binário vem do
/// ambiente (Nix) ou do PATH do usuário.
class TesseractTextRecognizer implements TextRecognizer {
  TesseractTextRecognizer({String? executable, this.language = 'por'})
    : _executable = executable ?? findExecutable();

  final String? _executable;
  final String language;

  /// Procura `tesseract` em `BESTFIN_TESSERACT` e depois no PATH.
  static String? findExecutable({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final override = env['BESTFIN_TESSERACT'];
    if (override != null && override.isNotEmpty) {
      return File(override).existsSync() ? override : null;
    }
    for (final dir in (env['PATH'] ?? '').split(':')) {
      if (dir.isEmpty) continue;
      final candidate = '$dir/tesseract';
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  @override
  bool get isAvailable => _executable != null;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async {
    final exe = _executable;
    if (exe == null) {
      throw const OcrException('tesseract não encontrado neste sistema.');
    }
    final ProcessResult result;
    try {
      result = await Process.run(exe, [
        path,
        'stdout',
        '-l',
        language,
        '--psm',
        '6',
        'tsv',
      ], stdoutEncoding: utf8);
    } on ProcessException catch (e) {
      throw OcrException('Falha ao executar o tesseract: ${e.message}');
    }
    if (result.exitCode != 0) {
      throw const OcrException('O tesseract não conseguiu ler a imagem.');
    }
    return parseTsv(result.stdout as String);
  }

  /// Converte a saída TSV do tesseract em linhas com geometria. Nível 5 são
  /// palavras; agrupamos por (bloco, parágrafo, linha) e ignoramos as de
  /// confiança negativa (sem texto).
  static RecognizedDocument parseTsv(String tsv) {
    final groups = <String, List<List<String>>>{};
    for (final raw in const LineSplitter().convert(tsv).skip(1)) {
      final c = raw.split('\t');
      if (c.length < 12 || c[0] != '5') continue;
      final text = c.sublist(11).join('\t').trim();
      if (text.isEmpty) continue;
      groups.putIfAbsent('${c[2]}.${c[3]}.${c[4]}', () => []).add(c);
    }
    final lines = <RecognizedLine>[];
    for (final words in groups.values) {
      double left = double.infinity, top = double.infinity;
      double right = 0, bottom = 0;
      for (final w in words) {
        final l = double.parse(w[6]);
        final t = double.parse(w[7]);
        left = l < left ? l : left;
        top = t < top ? t : top;
        final r = l + double.parse(w[8]);
        final b = t + double.parse(w[9]);
        right = r > right ? r : right;
        bottom = b > bottom ? b : bottom;
      }
      lines.add(
        RecognizedLine(
          text: words.map((w) => w.sublist(11).join('\t').trim()).join(' '),
          top: top,
          left: left,
          width: right - left,
          height: bottom - top,
        ),
      );
    }
    return RecognizedDocument(lines: sortRecognizedLines(lines));
  }

  @override
  Future<void> dispose() async {}
}
