import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/domain/nip19.dart';

// Identidade dummy — nunca usada em produção.
const _kPayload =
    'BESTFIN:1:0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF';
// Vetor público da NIP-19 (nip19.md) — identidade dummy para o parser.
const _kNsec =
    'nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5';
const _kMnemonic =
    'abandon amount liar amount expire adjust cage candy arch gather drum '
    'bullet absurd math era live bid rhythm alien crouch range attend '
    'journey unaware';

bool get _sopsAvailable => Process.runSync('sops', ['--version']).exitCode == 0;

bool get _hasAgeKey {
  final fromEnv = Platform.environment['SOPS_AGE_KEY_FILE'];
  if (fromEnv != null && File(fromEnv).existsSync()) return true;
  final home = Platform.environment['HOME'];
  return home != null && File('$home/.config/sops/age/keys.txt').existsSync();
}

void main() {
  group('extractIdentityContent', () {
    test('payload solto em texto plano', () {
      expect(extractIdentityContent(_kPayload), _kPayload);
    });

    test('nsec solto em texto plano', () {
      expect(extractIdentityContent(_kNsec), _kNsec);
      expect(extractIdentityContent('  $_kNsec\n'), _kNsec);
    });

    test('mnemônico solto em texto plano', () {
      expect(extractIdentityContent(_kMnemonic), _kMnemonic);
    });

    test('YAML com o payload como valor de chave (formato SOPS típico)', () {
      expect(
        extractIdentityContent('identity: $_kPayload\nsyncd: true\n'),
        _kPayload,
      );
    });

    test('YAML com nsec como valor de chave', () {
      expect(
        extractIdentityContent('identity: $_kNsec\nsyncd: true\n'),
        _kNsec,
      );
    });

    test('JSON com o payload como valor', () {
      expect(extractIdentityContent('{"identity": "$_kPayload"}'), _kPayload);
    });

    test('JSON com nsec como valor', () {
      expect(extractIdentityContent('{"identity": "$_kNsec"}'), _kNsec);
    });

    test('YAML com mnemônico como valor', () {
      expect(extractIdentityContent('identity: $_kMnemonic\n'), _kMnemonic);
    });

    test('bloco de três linhas do `bestfin keygen` (nsec/npub/pubkey)', () {
      // Exatamente o que `bestfin keygen > sync.key` grava.
      final pubkeyHex = E2ECryptoService.nostrPubkeyFromPrivkey(
        E2ECryptoService.bytesToHex(Nip19.nsecToPrivkeyBytes(_kNsec)),
      );
      final keyFile =
          'nsec: $_kNsec\n'
          'npub: ${Nip19.npubFromPubkeyHex(pubkeyHex)}\n'
          'pubkey: $pubkeyHex\n';

      expect(extractIdentityContent(keyFile), _kNsec);
      expect(extractIdentityContent(keyFile.trimRight()), _kNsec);
    });

    test('conteúdo sem identidade retorna null', () {
      expect(extractIdentityContent('chave: valor qualquer\n'), isNull);
      expect(extractIdentityContent('BESTFIN:2:zzz'), isNull);
    });

    test('nsec com checksum inválido retorna null', () {
      final badNsec = '${_kNsec.substring(0, _kNsec.length - 1)}q';
      expect(extractIdentityContent(badNsec), isNull);
      expect(extractIdentityContent('identity: $badNsec\n'), isNull);
    });
  });

  group('runSyncDaemon', () {
    test('key-file com o bloco de três linhas do keygen é aceito', () async {
      final pubkeyHex = E2ECryptoService.nostrPubkeyFromPrivkey(
        E2ECryptoService.bytesToHex(Nip19.nsecToPrivkeyBytes(_kNsec)),
      );
      final tmp = Directory.systemTemp.createTempSync('syncd-keygen');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final keyFile = File('${tmp.path}/sync.key')
        ..writeAsStringSync(
          'nsec: $_kNsec\n'
          'npub: ${Nip19.npubFromPubkeyHex(pubkeyHex)}\n'
          'pubkey: $pubkeyHex\n',
        );

      final identity = extractIdentityContent(keyFile.readAsStringSync());
      expect(identity, _kNsec);
      final material = await parseIdentity(identity!);
      expect(material.backupSecret, _kNsec);
      expect(material.pubkeyHex, pubkeyHex);
    });

    test('key-file com nsec de checksum inválido sai com exit 1', () async {
      final tmp = Directory.systemTemp.createTempSync('syncd-nsec-invalido');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final keyFile = File('${tmp.path}/sync.nsec')
        ..writeAsStringSync('${_kNsec.substring(0, _kNsec.length - 1)}q\n');

      // runSyncDaemon fecha o db nos caminhos de erro.
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      expect(await runSyncDaemon(db: db, keyFile: keyFile.path), 1);
    });

    test('key-file com nsec de escalar inválido sai com exit 1', () async {
      // 32 bytes zero: `extractIdentityContent` aceita (o checksum bech32
      // vale), então o daemon chega ao `parseIdentity`, que precisa falhar com
      // FormatException em vez de estourar TypeError no bip340.
      final zeroScalarNsec = Nip19.nsecFromPrivkeyHex('0' * 64);
      expect(extractIdentityContent(zeroScalarNsec), zeroScalarNsec);

      final tmp = Directory.systemTemp.createTempSync('syncd-nsec-escalar');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final keyFile = File('${tmp.path}/sync.nsec')
        ..writeAsStringSync('identity: $zeroScalarNsec\n');

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      expect(await runSyncDaemon(db: db, keyFile: keyFile.path), 1);
    });
  });

  group('decryptKeyFileWithSops', () {
    test(
      'descriptografa YAML cifrado com SOPS e extrai a identidade',
      () async {
        if (!_sopsAvailable || !_hasAgeKey) {
          // Ambiente sem sops/chave age (ex: CI) — não é o alvo deste teste.
          return;
        }
        final tmp = Directory.systemTemp.createTempSync('syncd-sops-test');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final plain = File('${tmp.path}/identity.yaml')
          ..writeAsStringSync('identity: $_kPayload\n');

        // O .sops.yaml da raiz só casa com caminhos do projeto — use
        // --filename-override para reaproveitar as regras de chave age.
        final enc = File('${tmp.path}/identity.enc.yaml');
        final encResult = Process.runSync('sops', [
          '-e',
          '--filename-override',
          'secrets.enc.yaml',
          '--output',
          enc.path,
          plain.path,
        ]);
        expect(
          encResult.exitCode,
          0,
          reason: 'sops -e falhou: ${encResult.stderr}',
        );

        final decrypted = await decryptKeyFileWithSops(enc.path);
        expect(decrypted, isNotNull);
        expect(extractIdentityContent(decrypted!), isNotNull);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test('retorna null para arquivo inexistente', () async {
      expect(
        await decryptKeyFileWithSops(
          '/tmp/syncd-inexistente-${DateTime.now().millisecondsSinceEpoch}.yaml',
        ),
        isNull,
      );
    });
  });
}
