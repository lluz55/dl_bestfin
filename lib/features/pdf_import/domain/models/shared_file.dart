/// MimeType normalizado de um extrato OFX compartilhado (task 87).
const String kSharedOfxMimeType = 'application/x-ofx';

/// MimeType normalizado de um extrato CSV compartilhado (task 87).
const String kSharedCsvMimeType = 'text/csv';

/// Um arquivo recebido de outro app via "Compartilhar para o BestFin".
///
/// O conteúdo é copiado pela camada nativa para o cache do app; aqui só
/// circulam o caminho local e o mimeType — nunca o `content://` original,
/// nome do arquivo ou qualquer dado do comprovante.
class SharedFile {
  const SharedFile({required this.path, required this.mimeType});

  /// Caminho absoluto no cache do app (apagado após a importação).
  final String path;

  /// `application/pdf`, `image/*` ou, para extratos, [kSharedOfxMimeType] /
  /// [kSharedCsvMimeType] — a camada nativa normaliza nesses dois os vários
  /// tipos usados para OFX e CSV.
  final String mimeType;

  bool get isPdf => mimeType == 'application/pdf';

  bool get isImage => mimeType.startsWith('image/');

  /// Extrato bancário em OFX ou CSV, aberto na importação de extrato.
  bool get isStatement =>
      mimeType == kSharedOfxMimeType || mimeType == kSharedCsvMimeType;

  bool get isSupported => isPdf || isImage || isStatement;

  @override
  String toString() => 'SharedFile($mimeType)';
}

/// Arquivos compartilhados agrupados para o fluxo de importação.
class SharedImportRequest {
  const SharedImportRequest({required this.files});

  final List<SharedFile> files;

  bool get isEmpty => files.isEmpty;

  List<String> get pdfPaths => [
    for (final file in files)
      if (file.isPdf) file.path,
  ];

  List<String> get imagePaths => [
    for (final file in files)
      if (file.isImage) file.path,
  ];

  /// Todos os caminhos temporários, para apagar em sucesso, erro ou
  /// cancelamento.
  List<String> get allPaths => [for (final file in files) file.path];
}
