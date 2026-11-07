import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:bestfin/core/utils/documents_dir.dart';

/// Resolve o caminho do `bestfin.sqlite` no desktop (CLI/TUI) sem depender do
/// `path_provider` — ele quebra quando o `xdg-user-dir` não está no PATH
/// (NixOS minimal, `nix run .#bestfin` sem devShell).
///
/// Usa a mesma resolução da GUI (`app_paths.dart` →
/// [resolveLinuxDocumentsDir]): banco gráfico e banco do terminal têm de ser o
/// mesmo arquivo.
///
/// Flag `--db <path>` sempre tem prioridade quando fornecida.
String resolveBestfinDbPath({String? override}) {
  if (override != null && override.trim().isNotEmpty) {
    return override.trim();
  }
  return p.join(resolveLinuxDocumentsDir().path, 'bestfin.sqlite');
}

/// Caminho do arquivo de banco, criando o diretório pai quando necessário.
File bestfinDbFile(String dbPath) {
  final file = File(dbPath);
  final dir = Directory(p.dirname(dbPath));
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return file;
}
