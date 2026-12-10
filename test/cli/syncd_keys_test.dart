import 'dart:io';

import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/cli/syncd_identity.dart';
import 'package:bestfin/cli/syncd_keys.dart';
import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late String keyPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('syncd_keys_test');
    keyPath = '${dir.path}/sub/key.yaml';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String?> noApp() async => null;
  Future<SyncdIdentityLookup> noSyncd() async =>
      const SyncdIdentityLookup(unitFound: false);

  test('writeKeyFile grava YAML 0600 que o syncd lê de volta', () async {
    final id = await generateNsecIdentity();
    await writeKeyFile(keyPath, id);
    expect(File(keyPath).readAsStringSync(), startsWith('identity: nsec1'));
    expect((await readIdentityKeyFile(keyPath))?.pubkeyHex, id.pubkeyHex);
    if (!Platform.isWindows) {
      expect(File(keyPath).statSync().mode & 0x1FF, 0x180); // 0600
    }
  });

  test('accept grava nsec e payload legado; é idempotente', () async {
    final id = await generateNsecIdentity();
    expect(await runSyncdAccept(keyFile: keyPath, key: id.backupSecret), 0);
    expect((await readIdentityKeyFile(keyPath))?.pubkeyHex, id.pubkeyHex);
    expect(await runSyncdAccept(keyFile: keyPath, key: id.backupSecret), 0);

    final legacyPath = '${dir.path}/legacy.yaml';
    final legacyPayload = E2ECryptoService.masterKeyToQrPayload(
      E2ECryptoService.generateMasterKey(),
    );
    expect(await runSyncdAccept(keyFile: legacyPath, key: legacyPayload), 0);
    final legacy = await readIdentityKeyFile(legacyPath);
    expect(legacy?.pairingPayload, legacyPayload);
  });

  test('accept recusa trocar a identidade sem --force', () async {
    final a = await generateNsecIdentity();
    final b = await generateNsecIdentity();
    await writeKeyFile(keyPath, a);
    expect(await runSyncdAccept(keyFile: keyPath, key: b.backupSecret), 1);
    expect((await readIdentityKeyFile(keyPath))?.pubkeyHex, a.pubkeyHex);
    expect(
      await runSyncdAccept(keyFile: keyPath, key: b.backupSecret, force: true),
      0,
    );
    expect((await readIdentityKeyFile(keyPath))?.pubkeyHex, b.pubkeyHex);
  });

  test('accept rejeita chave inválida sem criar arquivo', () async {
    expect(await runSyncdAccept(keyFile: keyPath, key: 'lixo'), 1);
    expect(File(keyPath).existsSync(), isFalse);
  });

  test('accept --from-app copia a identidade do app', () async {
    final id = await generateNsecIdentity();
    expect(
      await runSyncdAccept(
        keyFile: keyPath,
        loadAppPayload: () async => id.pairingPayload,
      ),
      0,
    );
    expect((await readIdentityKeyFile(keyPath))?.pubkeyHex, id.pubkeyHex);
    expect(
      await runSyncdAccept(keyFile: '$keyPath.2', loadAppPayload: noApp),
      1,
    );
  });

  group('pair', () {
    test('usa o key-file do syncd antes do app', () async {
      await writeKeyFile(keyPath, await generateNsecIdentity());
      var appCalled = false;
      final code = await runPair(
        loadAppPayload: () async {
          appCalled = true;
          return null;
        },
        lookupSyncd: () async =>
            SyncdIdentityLookup(path: keyPath, unitFound: true),
      );
      expect(code, 0);
      expect(appCalled, isFalse);
    });

    test('cai para o app quando não há syncd', () async {
      final id = await generateNsecIdentity();
      expect(
        await runPair(
          loadAppPayload: () async => id.pairingPayload,
          lookupSyncd: noSyncd,
        ),
        0,
      );
    });

    test('falha sem identidade; --from syncd não consulta o app', () async {
      expect(await runPair(loadAppPayload: noApp, lookupSyncd: noSyncd), 1);
      final id = await generateNsecIdentity();
      expect(
        await runPair(
          from: PairSource.syncd,
          loadAppPayload: () async => id.pairingPayload,
          lookupSyncd: noSyncd,
        ),
        1,
      );
    });

    test('--key-file explícito dispensa a descoberta', () async {
      await writeKeyFile(keyPath, await generateNsecIdentity());
      expect(
        await runPair(
          keyFile: keyPath,
          loadAppPayload: noApp,
          lookupSyncd: () async => fail('não deveria procurar o syncd'),
        ),
        0,
      );
    });
  });
}
