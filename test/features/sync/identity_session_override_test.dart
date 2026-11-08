import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/features/sync/data/services/nostr_sync_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/domain/models/sync_identity.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    NostrSyncService.inMemoryIdentityOverride = null;
    await db.close();
  });

  group('NostrSyncService (sem keyring)', () {
    test(
      'importIdentity não estoura quando o armazenamento seguro falha',
      () async {
        final identity = await generateNsecIdentity();
        final transport = NostrSyncService(db);

        final imported = await transport.importIdentity(identity.backupSecret);

        expect(imported.publicKey, identity.pubkeyHex);
        // No ambiente de teste não há plugin de armazenamento seguro: o import
        // continua (identidade vale para a sessão) e o erro fica registrado.
        expect(transport.lastPersistenceError, isNotNull);
      },
    );

    test('override em memória é consumido por loadIdentity (uma vez)', () async {
      final identity = await generateNsecIdentity();
      NostrSyncService.inMemoryIdentityOverride = identity;

      final transport = NostrSyncService(db);
      final loaded = await transport.loadIdentity();

      expect(loaded, isNotNull);
      expect(loaded!.publicKey, identity.pubkeyHex);
      expect(NostrSyncService.inMemoryIdentityOverride, isNull);
    });
  });

  group('readIdentityKeyFile', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('bestfin-keyfile-'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('aceita o bloco de 3 linhas do keygen', () async {
      final identity = await generateNsecIdentity();
      final file = File('${tmp.path}/sync.key')
        ..writeAsStringSync(
          'nsec: ${identity.backupSecret}\n'
          'npub: ${identity.npub}\n'
          'pubkey: ${identity.pubkeyHex}\n',
        );

      final material = await readIdentityKeyFile(file.path);

      expect(material, isNotNull);
      expect(material!.pubkeyHex, identity.pubkeyHex);
      expect(material.kind, SyncIdentityKind.nsec);
    });

    test('nsec solto também vale', () async {
      final identity = await generateNsecIdentity();
      final file = File('${tmp.path}/solto.key')
        ..writeAsStringSync(identity.backupSecret);
      final material = await readIdentityKeyFile(file.path);
      expect(material?.pubkeyHex, identity.pubkeyHex);
    });

    test('arquivo inexistente ou sem identidade válida → null', () async {
      expect(
        await readIdentityKeyFile('${tmp.path}/nao-existe.key'),
        isNull,
      );
      final garbage = File('${tmp.path}/lixo.key')
        ..writeAsStringSync('isto não é uma chave\n');
      expect(await readIdentityKeyFile(garbage.path), isNull);
    });
  });
}
