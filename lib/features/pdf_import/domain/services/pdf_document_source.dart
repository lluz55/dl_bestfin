import 'dart:typed_data';

/// Abre um PDF para o fluxo de importação.
///
/// O `ImportPdfUseCase` recebe um loader por construtor para que os testes
/// possam rodar sem o PDFium (pdfrx), que não é carregado em `flutter test`.
/// Em produção o loader padrão é [openPdfrxDocument].
typedef PdfDocumentLoader = Future<PdfImportDocument> Function(Uint8List bytes);

/// Documento aberto, independente da biblioteca de PDF usada.
abstract class PdfImportDocument {
  int get pageCount;

  PdfImportPage pageAt(int index);

  Future<void> dispose();
}

/// Página de um PDF aberto.
abstract class PdfImportPage {
  /// Texto da camada de texto. Vazio (ou quase) em páginas escaneadas.
  Future<String> loadText();

  /// Renderiza a página inteira com fundo branco e codifica em PNG.
  ///
  /// A largura final é [targetWidth] pixels; a altura é proporcional.
  Future<Uint8List> renderPng({required int targetWidth});
}
