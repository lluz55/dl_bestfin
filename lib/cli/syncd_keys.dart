import 'dart:convert';
import 'dart:io';

import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/cli/syncd_identity.dart';
import 'package:bestfin/cli/tui/qr.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';

/// Pareamento pela linha de comando (task 90).
///
/// - `bestfin pair`: mostra o QR (e, com `--code`, o código) para adicionar
///   outro dispositivo. A identidade vem do `--key-file`/`BESTFIN_SYNC_KEYFILE`,
///   do `syncd` desta máquina (unit systemd, ver [lookupSyncdIdentity]) ou do
///   app Linux/TUI, nessa ordem.
/// - `bestfin syncd accept`: grava no key-file do daemon a identidade de um
///   dispositivo que já tem dados (`nsec1…`, `BESTFIN:1:<hex>` ou mnemônico),
///   lida do stdin para não ficar no histórico do shell — ou, com
///   `--from-app`, a do app Linux/TUI desta máquina.
///
/// A identidade nova continua vindo do `bestfin keygen` (syncd) ou da TUI.
/// O material da chave nunca é logado; o key-file é gravado com 0600.

/// Resolve o caminho do key-file (`--key-file` ou `BESTFIN_SYNC_KEYFILE`).
String? resolveKeyFilePath(String? keyFile) {
  final path = keyFile ?? Platform.environment['BESTFIN_SYNC_KEYFILE'];
  if (path == null || path.trim().isEmpty) return null;
  return path.trim();
}

/// Conteúdo do key-file: YAML de uma chave, já no formato que o `sops -e`
/// aceita (o SOPS não cifra strings soltas) e que o `syncd` lê.
String keyFileContentFor(SyncKeyMaterial material) =>
    'identity: ${material.backupSecret}\n';

/// Grava o key-file de forma atômica e com permissão 0600 desde a criação.
Future<void> writeKeyFile(String path, SyncKeyMaterial material) async {
  final target = File(path);
  await target.parent.create(recursive: true);
  final tmp = File('$path.tmp-$pid');
  await tmp.writeAsString('');
  if (!Platform.isWindows) {
    await Process.run('chmod', ['600', tmp.path]);
  }
  await tmp.writeAsString(keyFileContentFor(material), flush: true);
  await tmp.rename(target.path);
}

Future<SyncKeyMaterial?> _parseOrNull(String? raw) async {
  if (raw == null) return null;
  final token = extractIdentityContent(raw.trim());
  if (token == null) return null;
  try {
    return await parseIdentity(token);
  } on FormatException {
    return null;
  }
}

/// `bestfin syncd accept [--key-file <path>] [--force] [--from-app] [<chave>]`.
///
/// Sem `<chave>` (recomendado), lê do stdin — sem eco quando é um terminal,
/// ou via pipe. Com [loadAppPayload] (`--from-app`), usa a identidade do app.
Future<int> runSyncdAccept({
  String? keyFile,
  String? key,
  bool force = false,
  Future<String?> Function()? loadAppPayload,
}) async {
  final path = resolveKeyFilePath(keyFile);
  if (path == null) {
    stderr.writeln(
      'syncd accept: informe --key-file <path> (ou BESTFIN_SYNC_KEYFILE).',
    );
    return 2;
  }

  final SyncKeyMaterial? material;
  if (loadAppPayload != null) {
    material = await _parseOrNull(await loadAppPayload());
    if (material == null) {
      stderr.writeln(
        'syncd accept: o app/TUI desta máquina não tem identidade de sync.',
      );
      return 1;
    }
  } else {
    material = await _parseOrNull(key ?? _readSecretFromStdin());
    if (material == null) {
      stderr.writeln(
        'syncd accept: chave inválida — esperado nsec1…, BESTFIN:1:<hex> '
        '(`bestfin pair --code` em outra máquina) ou o mnemônico.',
      );
      return 1;
    }
  }

  if (File(path).existsSync()) {
    final current = await readIdentityKeyFile(path);
    if (current?.pubkeyHex == material.pubkeyHex) {
      stdout.writeln('syncd accept: o key-file já contém esta identidade.');
      return 0;
    }
    if (!force) {
      stderr.writeln(
        'syncd accept: o key-file já existe com outra identidade (ou cifrada '
        'com SOPS sem chave disponível). Use --force para substituir.',
      );
      return 1;
    }
  }

  await writeKeyFile(path, material);
  stdout
    ..writeln('syncd accept: identidade gravada no key-file (0600).')
    ..writeln('  npub: ${material.npub}')
    ..writeln(
      'Para cifrar com SOPS: sops -e -i <key-file>. Reinicie o syncd para '
      'aplicar.',
    );
  return 0;
}

/// Origem da identidade usada pelo `bestfin pair`.
enum PairSource { auto, syncd, app }

/// `bestfin pair [--key-file <path>] [--from syncd|app] [--code]`.
///
/// Ordem em `auto`: key-file explícito/env → syncd desta máquina → app.
Future<int> runPair({
  String? keyFile,
  PairSource from = PairSource.auto,
  bool showCode = false,
  required Future<String?> Function() loadAppPayload,
  Future<SyncdIdentityLookup> Function() lookupSyncd = lookupSyncdIdentity,
}) async {
  SyncKeyMaterial? material;
  String? origin;

  if (from != PairSource.app) {
    final explicit = resolveKeyFilePath(keyFile);
    String? path = explicit;
    if (path == null) {
      final lookup = await lookupSyncd();
      if (lookup.path == null && lookup.unreadablePath != null) {
        stderr.writeln(
          'pair: o key-file do syncd existe mas não é legível por este '
          'usuário — entre no grupo do serviço (re-login ou `newgrp`) ou use '
          '--key-file.',
        );
        if (from == PairSource.syncd) return 1;
      }
      path = lookup.path;
    }
    if (path != null) {
      material = await readIdentityKeyFile(path);
      if (material == null) {
        stderr.writeln(
          'pair: key-file ilegível ou inválido (sem permissão, ou o sops -d '
          'falhou).',
        );
        return 1;
      }
      origin = explicit != null ? 'key-file' : 'syncd desta máquina';
    }
  }

  if (material == null && from != PairSource.syncd) {
    material = await _parseOrNull(await loadAppPayload());
    if (material != null) origin = 'app Linux/TUI';
  }

  if (material == null) {
    stderr.writeln(
      'pair: nenhuma identidade encontrada (key-file, syncd ou app). Crie '
      'uma com `bestfin keygen > <key-file>` (syncd) ou na TUI '
      '(Sincronização → Identidade).',
    );
    return 1;
  }

  final payload = material.pairingPayload;
  stdout
    ..writeln('Identidade: $origin (${material.npub})')
    ..writeln()
    ..writeln(
      'ATENÇÃO: este QR/código CONTÉM a chave de sincronização. Quem tiver '
      'acesso a ele lê e altera todos os dados financeiros.',
    )
    ..writeln();
  for (final line in renderQr(payload)) {
    stdout.writeln('\x1B[30;47m$line\x1B[0m');
  }
  stdout
    ..writeln()
    ..writeln(
      'Android/app: Sincronização → Parear por QR. Outra máquina headless: '
      '`bestfin syncd accept --key-file <path>` e cole o código.',
    );
  if (showCode) {
    stdout
      ..writeln()
      ..writeln('Código: $payload');
  }
  return 0;
}

String? _readSecretFromStdin() {
  final interactive = stdin.hasTerminal;
  if (interactive) {
    stdout.write('Cole a chave (nsec1…, BESTFIN:1:… ou mnemônico): ');
    stdin.echoMode = false;
  }
  try {
    if (interactive) return stdin.readLineSync(encoding: utf8);
    // Pipe: aceita documento multi-linha (ex: saída do sops -d).
    final buf = StringBuffer();
    String? line;
    while ((line = stdin.readLineSync(encoding: utf8)) != null) {
      buf.writeln(line);
    }
    return buf.toString();
  } finally {
    if (interactive) {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }
}
