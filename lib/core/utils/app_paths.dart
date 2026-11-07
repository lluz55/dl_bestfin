import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:bestfin/core/utils/documents_dir.dart';

/// Diretório de "documentos" do app, multiplataforma.
///
/// No Android/iOS/Web/macOS/Windows o `path_provider` resolve corretamente.
/// No Linux ele delegaria ao `xdg-user-dir`, que:
///   * não vem instalado em algumas distros (NixOS minimal, containers Alpine);
///   * não está no PATH do binário bundleado pelo Flutter quando rodamos
///     `nix run .#bestfin` direto (sem passar pelo devShell).
///
/// Em ambos os casos o `path_provider_linux` lança
/// `MissingPlatformDirectoryException`, que estoura na abertura do SQLite
/// (`app_database.dart:640`). Por isso o Linux usa [resolveLinuxDocumentsDir],
/// a mesma função que a CLI/TUI usa — se as duas divergissem, o app gráfico e o
/// terminal abririam bancos diferentes.
Future<Directory> getAppDocumentsDirectory() async {
  if (!Platform.isLinux) {
    return getApplicationDocumentsDirectory();
  }
  return Future<Directory>.value(resolveLinuxDocumentsDir());
}
