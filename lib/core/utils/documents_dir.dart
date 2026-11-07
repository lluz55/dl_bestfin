import 'dart:io';

import 'package:path/path.dart' as p;

/// Diretório de documentos do BestFin no Linux desktop, sem depender do
/// Flutter/`path_provider` — por isso serve tanto à GUI (`app_paths.dart`)
/// quanto à CLI/TUI headless (`cli/db_path_resolver.dart`). Fonte única: se as
/// duas camadas divergirem, o app gráfico e o terminal abrem bancos diferentes.
///
/// Ordem de resolução:
/// 1. `$XDG_DOCUMENTS_DIR` — é o que a sessão XDG e o wrapper do flake exportam
///    (`$HOME/Documents`) e o mesmo valor que o `path_provider_linux` usaria.
/// 2. `xdg-user-dir DOCUMENTS` — só quando há sessão de shell; o fallback dele
///    (`$HOME`, quando `~/.config/user-dirs.dirs` não define o diretório) é
///    ignorado, senão o banco cairia em `~/bestfin.sqlite`.
/// 3. `~/Documents` / `~/Documentos` — preferindo a pasta que já tem banco (o
///    maior), senão a primeira existente (o banco novo nasce ali).
/// 4. `~/.local/share/bestfin/documents` — criado sob demanda.
///
/// [home] e [environment] existem para teste (sem tocar no ambiente real); com
/// [environment] injetado nenhum processo é executado.
Directory resolveLinuxDocumentsDir({
  String? home,
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  final homeDir = home ?? env['HOME'] ?? '/tmp';

  final xdgDocuments = env['XDG_DOCUMENTS_DIR'];
  if (xdgDocuments != null &&
      p.isAbsolute(xdgDocuments) &&
      Directory(xdgDocuments).existsSync()) {
    return Directory(xdgDocuments);
  }

  if (environment == null) {
    for (final candidate in _xdgUserDirCandidates()) {
      if (candidate.isEmpty || !p.isAbsolute(candidate)) continue;
      if (p.equals(p.normalize(candidate), p.normalize(homeDir))) continue;
      final dir = Directory(candidate);
      if (dir.existsSync()) return dir;
    }
  }

  Directory? best;
  int bestSize = -1;
  Directory? firstExisting;
  for (final name in const ['Documents', 'Documentos']) {
    final dir = Directory(p.join(homeDir, name));
    if (!dir.existsSync()) continue;
    firstExisting ??= dir;
    final db = File(p.join(dir.path, 'bestfin.sqlite'));
    if (!db.existsSync()) continue;
    final length = db.lengthSync();
    if (length > bestSize) {
      bestSize = length;
      best = dir;
    }
  }
  if (best != null) return best;
  if (firstExisting != null) return firstExisting;

  final fallback = Directory(
    p.join(homeDir, '.local', 'share', 'bestfin', 'documents'),
  );
  fallback.createSync(recursive: true);
  return fallback;
}

/// Tenta `xdg-user-dir DOCUMENTS` — o mesmo utilitário que o
/// `path_provider_linux` chama. Devolve lista vazia quando o binário não existe
/// (NixOS minimal, `nix run` sem devShell) ou quando o comando falha.
List<String> _xdgUserDirCandidates() {
  try {
    final result = Process.runSync('xdg-user-dir', ['DOCUMENTS']);
    if (result.exitCode == 0) {
      final out = (result.stdout as String).trim();
      if (out.isNotEmpty) return [out];
    }
  } on ProcessException {
    // Sem xdg-user-dir no PATH: cai nos diretórios convencionais.
  }
  return const <String>[];
}
