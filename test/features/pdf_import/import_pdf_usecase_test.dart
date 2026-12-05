import 'dart:io';
import 'dart:typed_data';

import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/pdf_document_source.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/import_pdf_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const _nubankText = r'''
NUBANK
Comprovante de Pix
Pix enviado
Valor R$ 50,00
Data 10/03/2024
Favorecido João da Silva
''';

/// Texto reconhecido por OCR de um comprovante genérico.
RecognizedDocument _receiptDocument() {
  const texts = [
    'Comprovante de transferência',
    'Pix enviado',
    r'Valor R$ 1.234,56',
    'Data 10/03/2024',
    'Favorecido João da Silva',
  ];
  var top = 0.0;
  return RecognizedDocument(
    lines: [
      for (final text in texts)
        RecognizedLine(
          text: text,
          top: (top += 24) - 24,
          left: 0,
          width: 400,
          height: 20,
        ),
    ],
  );
}

/// Gera um PDF em memória com as páginas informadas (uma lista de linhas por
/// página). O PDFium do pdfrx não é carregado no `flutter test`; por isso o
/// loader do use case é injetado com páginas fake que espelham este documento.
Future<Uint8List> _pdfBytes(List<List<String>> pages) async {
  final document = pw.Document();
  for (final lines in pages) {
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [for (final line in lines) pw.Text(line)],
        ),
      ),
    );
  }
  return document.save();
}

class _FakePage implements PdfImportPage {
  _FakePage(this.text);

  final String text;
  int renderCount = 0;

  @override
  Future<String> loadText() async => text;

  @override
  Future<Uint8List> renderPng({required int targetWidth}) async {
    renderCount++;
    expect(targetWidth, ImportPdfUseCase.ocrRenderWidth);
    return Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]);
  }
}

class _FakeDocument implements PdfImportDocument {
  _FakeDocument(this.pages);

  final List<_FakePage> pages;
  bool disposed = false;

  @override
  int get pageCount => pages.length;

  @override
  PdfImportPage pageAt(int index) => pages[index];

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeRecognizer implements TextRecognizer {
  _FakeRecognizer(this.document);

  final RecognizedDocument document;
  final List<String> paths = [];
  int calls = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async {
    calls++;
    paths.add(path);
    // O temporário precisa existir durante o reconhecimento.
    expect(File(path).existsSync(), isTrue);
    return document;
  }

  @override
  Future<void> dispose() async {}
}

ImportPdfUseCase _useCase({
  required List<String> pageTexts,
  TextRecognizer? recognizer,
  _FakeDocument? document,
}) {
  final doc =
      document ?? _FakeDocument([for (final t in pageTexts) _FakePage(t)]);
  return ImportPdfUseCase(
    textRecognizer: recognizer,
    documentLoader: (_) async => doc,
  );
}

void main() {
  group('ImportPdfUseCase', () {
    test('PDF com camada de texto não chama o motor de OCR', () async {
      final pdf = await _pdfBytes([
        [_nubankText],
      ]);
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');

      final recognizer = _FakeRecognizer(_receiptDocument());
      final document = _FakeDocument([_FakePage(_nubankText)]);
      final result = await _useCase(
        pageTexts: const [],
        recognizer: recognizer,
        document: document,
      ).parse(pdf);

      expect(recognizer.calls, 0);
      expect(document.disposed, isTrue);
      expect(result.ocrPageCount, 0);
      expect(result.warningMessage, isNull);

      final transaction = result.transactions.single;
      expect(transaction.origin, ImportOrigin.pdfText);
      expect(transaction.amountCents, 5000);
      expect(transaction.accountName, 'Conta Nubank');
    });

    test('página sem texto chama o motor e apaga o temporário', () async {
      final pdf = await _pdfBytes([const []]);
      final recognizer = _FakeRecognizer(_receiptDocument());
      final document = _FakeDocument([_FakePage('')]);

      final result = await _useCase(
        pageTexts: const [],
        recognizer: recognizer,
        document: document,
      ).parse(pdf);

      expect(recognizer.calls, 1);
      expect(result.ocrPageCount, 1);
      expect(result.warningMessage, isNull);

      final transaction = result.transactions.single;
      expect(transaction.origin, ImportOrigin.ocr);
      expect(transaction.amountCents, 123456);
      expect(transaction.accountName, '');
      expect(File(recognizer.paths.single).existsSync(), isFalse);
    });

    test('PDF escaneado sem motor devolve a mensagem do §8.4', () async {
      final pdf = await _pdfBytes([const []]);
      final useCase = _useCase(pageTexts: const ['']);

      await expectLater(
        useCase.parse(pdf),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Este PDF é uma imagem escaneada e o reconhecimento de texto não '
                'está disponível nesta plataforma.',
          ),
        ),
      );
    });

    test('limite de 10 páginas por OCR devolve aviso', () async {
      final pdf = await _pdfBytes([for (var i = 0; i < 12; i++) const []]);
      final pages = [for (var i = 0; i < 12; i++) _FakePage('')];
      final recognizer = _FakeRecognizer(_receiptDocument());
      final progress = <String>[];

      final result = await _useCase(
        pageTexts: const [],
        recognizer: recognizer,
        document: _FakeDocument(pages),
      ).parse(pdf, onProgress: progress.add);

      expect(recognizer.calls, 10);
      expect(result.ocrPageCount, 10);
      expect(result.skippedOcrPageCount, 2);
      expect(result.warningMessage, contains('mais de 10'));
      expect(progress.first, 'Reconhecendo página 1 de 12…');
      expect(progress.last, 'Reconhecendo página 10 de 12…');
      expect(pages.fold<int>(0, (sum, page) => sum + page.renderCount), 10);
      expect(
        recognizer.paths.every((path) => !File(path).existsSync()),
        isTrue,
      );
    });

    test('página de OCR define origin ocr para o resultado inteiro', () async {
      final pdf = await _pdfBytes([
        [_nubankText],
        const [],
      ]);
      final recognizer = _FakeRecognizer(_receiptDocument());

      final result = await _useCase(
        pageTexts: const [],
        recognizer: recognizer,
        document: _FakeDocument([_FakePage(_nubankText), _FakePage('')]),
      ).parse(pdf);

      expect(recognizer.calls, 1);
      expect(
        result.transactions.every((t) => t.origin == ImportOrigin.ocr),
        isTrue,
      );
      expect(result.transactions.every((t) => t.accountName.isEmpty), isTrue);
    });
  });
}
