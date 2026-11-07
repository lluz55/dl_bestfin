import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/services/nostr_sync_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// Vetor legado (mesmo de e2e_crypto_legacy_vectors_test.dart).
const _legacyMnemonic =
    'abandon amount liar amount expire adjust cage candy arch gather drum '
    'bullet absurd math era live bid rhythm alien crouch range attend '
    'journey unaware';
const _legacyPubkeyHex =
    '8acf2fc73487ad6665321d8f1dad02ed317e44a0c84fbb87646cea507268cd38';
const _legacyPayload =
    'BESTFIN:1:000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  final services = <NostrSyncService>[];

  NostrSyncService newService() {
    final service = NostrSyncService(db, relays: const []);
    services.add(service);
    return service;
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    for (final service in services) {
      await service.dispose();
    }
    services.clear();
    await db.close();
  });

  test(
    'identidade nsec persiste o próprio nsec e recarrega a mesma chave',
    () async {
      final created = await newService().createIdentity();
      expect(created.backupSecret, startsWith('nsec1'));

      final reloaded = newService();
      final identity = await reloaded.loadIdentity();

      expect(identity, isNotNull);
      expect(identity!.publicKey, created.identity.publicKey);
      expect(identity.kind.name, 'nsec');
      expect(identity.npub, created.identity.npub);
      // O nsec — e não um mnemônico — é o que volta do secure storage.
      expect(reloaded.pairingPayload, created.backupSecret);
      expect(reloaded.masterKey, isNotNull);
    },
  );

  test('identidade legada continua persistindo/derivando como antes', () async {
    final imported = await newService().importIdentity(_legacyMnemonic);
    expect(imported.publicKey, _legacyPubkeyHex);

    final reloaded = newService();
    final identity = await reloaded.loadIdentity();

    expect(identity, isNotNull);
    expect(identity!.publicKey, _legacyPubkeyHex);
    expect(identity.kind.name, 'legacy');
    // QR legado continua sendo o payload compacto BESTFIN:1:<hex>.
    expect(reloaded.pairingPayload, _legacyPayload);
  });

  test('signOut remove identidade e o backup do secure storage', () async {
    final service = newService();
    await service.createIdentity();
    await service.signOut();

    final reloaded = newService();
    expect(await reloaded.loadIdentity(), isNull);
    expect(reloaded.pairingPayload, isNull);
  });
}
