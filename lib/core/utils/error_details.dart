/// Monta o texto de "detalhes técnicos" de um erro para exibir/copiar na UI.
///
/// Caminhos de arquivo (inclusive o do banco de dados local) são trocados por
/// `<caminho>` — o detalhe serve para diagnóstico, não deve expor a estrutura
/// de diretórios do aparelho. Referências `package:` do stack trace são
/// preservadas.
String describeErrorForUser(
  Object error, {
  StackTrace? stackTrace,
  int maxStackLines = 8,
}) {
  final buffer = StringBuffer()
    ..writeln('Tipo: ${error.runtimeType}')
    ..writeln('Mensagem: ${redactFilePaths(error.toString())}');
  if (stackTrace != null && maxStackLines > 0) {
    final lines = stackTrace
        .toString()
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .take(maxStackLines)
        .map(redactFilePaths);
    if (lines.isNotEmpty) {
      buffer
        ..writeln('Pilha:')
        ..writeAll(lines, '\n');
    }
  }
  return buffer.toString().trimRight();
}

// Caminho absoluto POSIX (`/a/b/c`), `file://`, ou Windows (`C:\a\b`). O
// lookbehind evita casar o meio de `package:app/arquivo.dart`.
final RegExp _posixPath = RegExp(r'''(?<![\w:.])/(?:[^\s/:"']+/)+[^\s:"']*''');
final RegExp _fileUri = RegExp(r'''file:/+[^\s"']+''');
final RegExp _windowsPath = RegExp(r'''\b[A-Za-z]:\\[^\s:"']+''');

/// Substitui caminhos de arquivo em [text] por `<caminho>`.
String redactFilePaths(String text) {
  return text
      .replaceAll(_fileUri, '<caminho>')
      .replaceAll(_windowsPath, '<caminho>')
      .replaceAll(_posixPath, '<caminho>');
}
