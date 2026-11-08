library;

import 'dart:io';

/// Descoberta da identidade do `syncd` na **mesma máquina**.
///
/// O daemon (unit `bestfin-syncd.service`) recebe a chave por `--key-file`.
/// Em vez de o usuário copiar o segredo para um arquivo próprio, a CLI/TUI lê
/// o mesmo arquivo que o serviço já usa — desde que ele seja legível pelo
/// usuário (no módulo NixOS isso é `sops.shareWithUsers` + grupo).
///
/// Não há IPC nem entrega de chave por socket: só descobrimos o **caminho**
/// na unit e lemos o arquivo. O conteúdo descriptografado (SOPS) fica só em
/// memória, como no modo `--key-file`.

const defaultSyncdUnit = 'bestfin-syncd.service';

/// Caminho padrão do secret materializado pelo sops-nix no host.
const defaultSyncdKeyFile = '/run/secrets/nostr/dl-bestfin-syncd';

/// Extrai o caminho de `--key-file` de uma linha `ExecStart` do systemd.
///
/// Aceita `--key-file /x`, `--key-file=/x` e valor entre aspas.
String? parseKeyFileFromExecStart(String execStart) {
  final match = RegExp(
    r'''--key-file(?:=|\s+)(?:"([^"]+)"|'([^']+)'|(\S+))''',
  ).firstMatch(execStart);
  if (match == null) return null;
  final value = match.group(1) ?? match.group(2) ?? match.group(3);
  if (value == null || value.isEmpty) return null;
  return value;
}

/// Resultado da descoberta: caminho utilizável e/ou o candidato que existe mas
/// não é legível pelo usuário atual (caso típico: grupo criado pelo NixOS mas
/// a sessão ainda não tem o grupo — precisa re-login ou `newgrp`).
class SyncdIdentityLookup {
  const SyncdIdentityLookup({
    this.path,
    this.unreadablePath,
    this.unitFound = false,
  });

  /// Arquivo legível, pronto para `--key-file`.
  final String? path;

  /// Arquivo que a unit aponta, mas o usuário não consegue ler.
  final String? unreadablePath;

  /// A unit foi encontrada (`systemctl show` devolveu ExecStart).
  final bool unitFound;
}

/// Descobre o key-file do `syncd` executando `systemctl show`.
///
/// [run] e [readable] existem para teste (sem systemd/arquivos reais).
Future<SyncdIdentityLookup> lookupSyncdIdentity({
  String unit = defaultSyncdUnit,
  Future<String?> Function(List<String> args)? run,
  bool Function(String path)? readable,
}) async {
  final canRead = readable ?? isReadable;
  final out = await (run ?? _runSystemctlShow)([
    'systemctl',
    'show',
    '-p',
    'ExecStart',
    '--value',
    unit,
  ]);
  final fromUnit = out == null ? null : parseKeyFileFromExecStart(out);
  if (fromUnit != null) {
    if (canRead(fromUnit)) {
      return SyncdIdentityLookup(path: fromUnit, unitFound: true);
    }
    // A unit existe mas o arquivo não é legível: guarda o candidato para a
    // mensagem explicar grupo/permissão em vez de “não encontrado”.
    if (File(fromUnit).existsSync()) {
      return SyncdIdentityLookup(
        unreadablePath: fromUnit,
        unitFound: true,
      );
    }
  }
  if (canRead(defaultSyncdKeyFile)) {
    return SyncdIdentityLookup(
      path: defaultSyncdKeyFile,
      unitFound: out != null,
    );
  }
  return SyncdIdentityLookup(unitFound: out != null);
}

/// Atalho que devolve só o caminho legível (ou `null`).
Future<String?> discoverSyncdKeyFile({
  String unit = defaultSyncdUnit,
  Future<String?> Function(List<String> args)? run,
  bool Function(String path)? readable,
}) async {
  final lookup = await lookupSyncdIdentity(
    unit: unit,
    run: run,
    readable: readable,
  );
  return lookup.path;
}

/// Um arquivo é utilizável se existe e abre para leitura (checa a permissão
/// de fato — `exists` sozinho passaria num secret `0400` de outro usuário).
bool isReadable(String path) {
  final file = File(path);
  if (!file.existsSync()) return false;
  try {
    final raf = file.openSync();
    try {
      raf.readSync(1);
    } finally {
      raf.closeSync();
    }
    return true;
  } on FileSystemException {
    return false;
  }
}

Future<String?> _runSystemctlShow(List<String> args) async {
  try {
    final result = await Process.run(args.first, args.sublist(1));
    if (result.exitCode != 0) return null;
    return (result.stdout as String?)?.trim();
  } on ProcessException {
    return null;
  }
}
