import 'dart:io';

import 'package:bestfin/features/pdf_import/data/parsers/bb_comprovante_parser.dart';
import 'package:bestfin/features/pdf_import/data/parsers/nubank_comprovante_parser.dart';
import 'package:bestfin/features/pdf_import/data/parsers/nubank_fatura_parser.dart';
import 'package:bestfin/features/pdf_import/data/parsers/pdf_bank_parser.dart';
import 'package:bestfin/features/pdf_import/data/pdf/pdfrx_pdf_document.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_import_result.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/pdf_document_source.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Callback de progresso do OCR de PDF. Recebe uma mensagem pronta para a UI,
/// ex.: `Reconhecendo página 2 de 5…`.
typedef PdfImportProgressCallback = void Function(String message);

/// Importa transações de um PDF.
///
/// Páginas com camada de texto são lidas diretamente; páginas escaneadas
/// (menos de 20 caracteres alfanuméricos) passam pelo [TextRecognizer] quando
/// há motor disponível. O documento inteiro recebe [ImportOrigin.ocr] quando
/// qualquer página veio de OCR. O texto reconhecido nunca é logado.
class ImportPdfUseCase {
  const ImportPdfUseCase({
    TextRecognizer? textRecognizer,
    PdfDocumentLoader? documentLoader,
    ReceiptExtractor extractor = const ReceiptExtractor(),
  }) : _textRecognizer = textRecognizer,
       _documentLoader = documentLoader,
       _extractor = extractor;

  /// Largura alvo da renderização de uma página para OCR.
  static const int ocrRenderWidth = 1600;

  /// Máximo de páginas escaneadas enviadas ao motor em um documento.
  static const int maxOcrPages = 10;

  /// Abaixo disso a página é considerada imagem (sem camada de texto útil).
  static const int _minUsefulCharacters = 20;

  static const String _noOcrMessage =
      'Este PDF é uma imagem escaneada e o reconhecimento de texto não está '
      'disponível nesta plataforma.';

  static const String _engineFailureMessage =
      'Falha ao reconhecer o texto. Tente novamente.';

  static final List<PdfBankParser> _parsers = [
    NubankFaturaParser(),
    NubankComprovanteParser(),
    BBComprovanteParser(),
  ];

  final TextRecognizer? _textRecognizer;
  final PdfDocumentLoader? _documentLoader;
  final ReceiptExtractor _extractor;

  /// API de compatibilidade usada pela TUI: devolve só as transações.
  Future<List<PdfParsedTransaction>> call(Uint8List pdfBytes) async {
    final result = await parse(pdfBytes);
    return result.transactions;
  }

  /// Importa o PDF e devolve transações + aviso de OCR.
  Future<PdfImportResult> parse(
    Uint8List pdfBytes, {
    PdfImportProgressCallback? onProgress,
  }) async {
    final loader = _documentLoader ?? openPdfrxDocument;
    final document = await loader(pdfBytes);
    try {
      return await _parseDocument(document, onProgress: onProgress);
    } finally {
      await document.dispose();
    }
  }

  Future<PdfImportResult> _parseDocument(
    PdfImportDocument document, {
    PdfImportProgressCallback? onProgress,
  }) async {
    final pages = <_PageContent>[];
    for (var index = 0; index < document.pageCount; index++) {
      final text = await document.pageAt(index).loadText();
      pages.add(_PageContent(pageIndex: index, text: text));
    }

    final imagePages = pages.where((page) => page.isImage).toList();
    final recognizer = _textRecognizer;

    if (imagePages.isNotEmpty &&
        (recognizer == null || !recognizer.isAvailable)) {
      // Só é "PDF escaneado" quando não há nenhuma camada de texto utilizável.
      if (pages.every((page) => page.isImage)) {
        throw const FormatException(_noOcrMessage);
      }
    }

    var ocrPageCount = 0;
    var skippedOcrPageCount = 0;

    if (recognizer != null && recognizer.isAvailable) {
      for (final page in imagePages) {
        if (ocrPageCount >= maxOcrPages) {
          skippedOcrPageCount++;
          continue;
        }
        onProgress?.call(
          'Reconhecendo página ${page.pageIndex + 1} de ${pages.length}…',
        );
        page.ocr = await _recognizePage(
          recognizer,
          document.pageAt(page.pageIndex),
          page.pageIndex,
        );
        ocrPageCount++;
      }
    }

    final usedOcr = pages.any(
      (page) => page.ocr != null && page.ocr!.fullText.trim().isNotEmpty,
    );
    final fullText = pages
        .map((page) => page.finalText)
        .where((text) => text.trim().isNotEmpty)
        .join('\n');

    final specific = _parseWithSpecificParsers(fullText);
    if (specific != null) {
      final transactions = usedOcr
          ? [
              for (final transaction in specific)
                transaction.copyWith(origin: ImportOrigin.ocr, accountName: ''),
            ]
          : specific;
      return PdfImportResult(
        transactions: transactions,
        ocrPageCount: ocrPageCount,
        skippedOcrPageCount: skippedOcrPageCount,
        warningMessage: _warningFor(skippedOcrPageCount),
      );
    }

    final extracted = _extractor.extract(
      RecognizedDocument(lines: _buildLines(pages)),
    );
    if (extracted != null) {
      final transaction = usedOcr
          ? extracted
          : extracted.copyWith(origin: ImportOrigin.pdfText);
      return PdfImportResult(
        transactions: [transaction],
        ocrPageCount: ocrPageCount,
        skippedOcrPageCount: skippedOcrPageCount,
        warningMessage: _warningFor(skippedOcrPageCount),
      );
    }

    throw const FormatException(
      'Formato de PDF não reconhecido. Suportados: Nubank Fatura, Nubank '
      'Comprovante/Pix, Banco do Brasil Comprovante. Se for um comprovante, '
      'tente uma foto mais nítida ou recorte a imagem.',
    );
  }

  List<PdfParsedTransaction>? _parseWithSpecificParsers(String fullText) {
    for (final parser in _parsers) {
      if (parser.canHandle(fullText)) {
        final result = parser.parse(fullText);
        if (result.isNotEmpty) return result;
      }
    }
    return null;
  }

  /// OCR de uma página: renderiza em PNG num temporário e apaga em `finally`.
  ///
  /// O texto reconhecido nunca é logado; só o tipo do erro, quando houver.
  Future<RecognizedDocument?> _recognizePage(
    TextRecognizer recognizer,
    PdfImportPage page,
    int pageIndex,
  ) async {
    String? tempPath;
    try {
      final png = await page.renderPng(targetWidth: ocrRenderWidth);
      tempPath = await _writeTempPng(png, pageIndex);
      return await recognizer.recognizeFile(tempPath);
    } on OcrException catch (error) {
      debugPrint('OCR de PDF falhou na página ${pageIndex + 1}: $error');
      throw const FormatException(_engineFailureMessage);
    } finally {
      if (tempPath != null) {
        try {
          final file = File(tempPath);
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Falha ao apagar temporário não deve interromper a importação.
        }
      }
    }
  }

  Future<String> _writeTempPng(Uint8List bytes, int pageIndex) async {
    final directory = await _tempDirectory();
    final name =
        'bestfin_ocr_${DateTime.now().microsecondsSinceEpoch}_$pageIndex.png';
    final file = File('${directory.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<Directory> _tempDirectory() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      // Em testes (e em plataformas sem o plugin) usa o temporário do sistema.
      return Directory.systemTemp;
    }
  }

  /// Converte as páginas em linhas para o [ReceiptExtractor]. Páginas de OCR
  /// preservam a geometria; páginas de camada de texto recebem geometria
  /// sintética (o extrator só precisa da ordem de leitura).
  List<RecognizedLine> _buildLines(List<_PageContent> pages) {
    final lines = <RecognizedLine>[];
    var top = 0.0;

    for (final page in pages) {
      final ocr = page.ocr;
      if (ocr != null) {
        lines.addAll(ocr.lines);
        for (final line in ocr.lines) {
          if (line.bottom > top) top = line.bottom;
        }
        continue;
      }

      for (final text in page.text.split('\n')) {
        if (text.trim().isEmpty) continue;
        lines.add(
          RecognizedLine(
            text: text,
            top: top,
            left: 0,
            width: text.length * 8.0,
            height: 12,
          ),
        );
        top += 16;
      }
    }

    return lines;
  }

  String? _warningFor(int skippedOcrPageCount) {
    if (skippedOcrPageCount <= 0) return null;
    return 'Este PDF tem mais de $maxOcrPages páginas escaneadas. '
        'As $maxOcrPages primeiras foram reconhecidas.';
  }

  /// Conta letras (com acento) e dígitos; pontuação e espaços não contam.
  static int _usefulCharacterCount(String text) {
    var count = 0;
    for (final rune in text.runes) {
      final isDigit = rune >= 0x30 && rune <= 0x39;
      final isAsciiLetter =
          (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);
      // Latin-1 Supplement + Latin Extended-A cobrem o português.
      final isAccentedLetter =
          (rune >= 0xC0 && rune <= 0x24F) && rune != 0xD7 && rune != 0xF7;
      if (isDigit || isAsciiLetter || isAccentedLetter) count++;
    }
    return count;
  }
}

class _PageContent {
  _PageContent({required this.pageIndex, required this.text});

  final int pageIndex;
  final String text;
  RecognizedDocument? ocr;

  bool get isImage =>
      ImportPdfUseCase._usefulCharacterCount(text) <
      ImportPdfUseCase._minUsefulCharacters;

  String get finalText => ocr?.fullText ?? text;
}
