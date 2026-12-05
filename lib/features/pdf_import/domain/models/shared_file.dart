/// Um arquivo recebido de outro app via "Compartilhar para o BestFin".
///
/// O conteúdo é copiado pela camada nativa para o cache do app; aqui só
/// circulam o caminho local e o mimeType — nunca o `content://` original,
/// nome do arquivo ou qualquer dado do comprovante.
class SharedFile {
  const SharedFile({required this.path, required this.mimeType});

  /// Caminho absoluto no cache do app (apagado após a importação).
  final String path;

  /// `application/pdf` ou `image/*`.
  final String mimeType;

  bool get isPdf => mimeType == 'application/pdf';

  bool get isImage => mimeType.startsWith('image/');

  bool get isSupported => isPdf || isImage;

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
