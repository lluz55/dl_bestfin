import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bestfin/features/pdf_import/domain/services/pdf_document_source.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:pdfrx/pdfrx.dart';

/// Loader de produção: abre o PDF com [PdfDocument.openData] (pdfrx/PDFium).
///
/// PDFs protegidos por senha são traduzidos para a mensagem de UI do §8.4.
/// A renderização e a codificação em PNG ficam assíncronas: o `render` do
/// pdfrx usa FFI e o `toByteData` do `dart:ui` precisa rodar no isolate da UI,
/// portanto não é possível mover a codificação para um `Isolate`/`compute`.
Future<PdfImportDocument> openPdfrxDocument(Uint8List bytes) async {
  try {
    final document = await PdfDocument.openData(bytes);
    return _PdfrxImportDocument(document);
  } on PdfPasswordException {
    throw const FormatException('Este PDF é protegido por senha.');
  }
}

class _PdfrxImportDocument implements PdfImportDocument {
  _PdfrxImportDocument(this._document);

  final PdfDocument _document;

  @override
  int get pageCount => _document.pages.length;

  @override
  PdfImportPage pageAt(int index) => _PdfrxImportPage(_document.pages[index]);

  @override
  Future<void> dispose() => _document.dispose();
}

class _PdfrxImportPage implements PdfImportPage {
  _PdfrxImportPage(this._page);

  final PdfPage _page;

  @override
  Future<String> loadText() async {
    final text = await _page.loadText();
    return text.fullText;
  }

  @override
  Future<Uint8List> renderPng({required int targetWidth}) async {
    if (targetWidth <= 0) {
      throw ArgumentError.value(targetWidth, 'targetWidth', 'deve ser > 0');
    }

    final pageWidth = _page.width;
    if (pageWidth <= 0) {
      throw StateError('Página do PDF sem dimensões para renderização.');
    }

    final scale = targetWidth / pageWidth;
    final targetHeight = (_page.height * scale).round().clamp(1, 1 << 20);

    final rendered = await _page.render(
      fullWidth: targetWidth.toDouble(),
      fullHeight: targetHeight.toDouble(),
      backgroundColor: const Color(0xFFFFFFFF),
    );
    if (rendered == null) {
      throw StateError('Falha ao renderizar a página do PDF.');
    }

    try {
      final image = await rendered.createImage();
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw StateError('Falha ao codificar a página do PDF em PNG.');
        }
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      rendered.dispose();
    }
  }
}
