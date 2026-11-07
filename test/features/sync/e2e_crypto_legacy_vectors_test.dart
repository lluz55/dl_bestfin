import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Vetores capturados ANTES da introdução da raiz nsec (2026-09). Travam o
// comportamento das identidades legadas: mnemônico BIP39 e
// `BESTFIN:1:<hex>` têm de continuar derivando exatamente a mesma privkey,
// pubkey, masterKey e `d`-tag, senão households antigas perdem acesso aos
// eventos já publicados no relay.
const _masterKeyHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const _mnemonic =
    'abandon amount liar amount expire adjust cage candy arch gather drum '
    'bullet absurd math era live bid rhythm alien crouch range attend '
    'journey unaware';
const _privkeyHex =
    'ef2746716cef64e47462a37e7bb81fc8a01da5d1e0e2e9388c02c7644c32de01';
const _pubkeyHex =
    '8acf2fc73487ad6665321d8f1dad02ed317e44a0c84fbb87646cea507268cd38';
const _qrPayload =
    'BESTFIN:1:000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F';
const _recoveryVerifier = 'PBx7UsFw66v7zUOUHSm5Kwi60rsPzI2-DryGaetGGqU=';

void main() {
  group('regressão legada (masterKey → mnemônico/QR → privkey Nostr)', () {
    test('masterKey ↔ mnemônico', () {
      final masterKey = E2ECryptoService.hexToBytes(_masterKeyHex);
      expect(E2ECryptoService.masterKeyToMnemonic(masterKey), _mnemonic);
      expect(
        E2ECryptoService.bytesToHex(
          E2ECryptoService.mnemonicToMasterKey(_mnemonic),
        ),
        _masterKeyHex,
      );
    });

    test('masterKey ↔ payload do QR de pareamento', () {
      final masterKey = E2ECryptoService.hexToBytes(_masterKeyHex);
      expect(E2ECryptoService.masterKeyToQrPayload(masterKey), _qrPayload);
      expect(E2ECryptoService.qrPayloadToMnemonic(_qrPayload), _mnemonic);
    });

    test('derivação HKDF da privkey e pubkey Nostr', () async {
      final masterKey = E2ECryptoService.hexToBytes(_masterKeyHex);
      final privkey = await E2ECryptoService.deriveNostrPrivkey(masterKey);
      expect(privkey, _privkeyHex);
      expect(E2ECryptoService.nostrPubkeyFromPrivkey(privkey), _pubkeyHex);
    });

    test('recovery verifier e d-tag de entidade', () async {
      final masterKey = E2ECryptoService.hexToBytes(_masterKeyHex);
      expect(
        await E2ECryptoService.computeRecoveryVerifier(masterKey),
        _recoveryVerifier,
      );

      final secondKey = E2ECryptoService.hexToBytes(
        'e8f32e723decf4051aefac8e2c93c9c5b214313817cdb01a1494b917c8436b35',
      );
      expect(
        await E2ECryptoService.deriveEntityTag(secondKey, 'account', 'abc'),
        'c69f95e2967a976509847e6e307cd9ab35c9ddf6c5235f3e7f398e64f1d71063',
      );
    });
  });

  group('raiz nsec', () {
    test('HKDF do masterKey a partir do nsec (vetor fixo)', () async {
      final nsecBytes = E2ECryptoService.hexToBytes(
        '67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa',
      );
      final masterKey = await E2ECryptoService.deriveMasterKeyFromNsec(
        nsecBytes,
      );
      expect(
        E2ECryptoService.bytesToHex(masterKey),
        '2bcf0047def84e0145f4bc355644fe413009673b01da06557ba2ecd6f67d62ae',
      );
    });

    test('salt diferente do legado (raízes independentes)', () async {
      final nsecBytes = E2ECryptoService.hexToBytes(
        '67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa',
      );
      final fromNsec = await E2ECryptoService.deriveMasterKeyFromNsec(
        nsecBytes,
      );
      // A privkey Nostr derivada da masterKey do nsec tem de diferir do vetor
      // legado fixo deste arquivo — e o mesmo HKDF aplicado à masterKey legada
      // continua batendo exatamente nele.
      expect(
        await E2ECryptoService.deriveNostrPrivkey(fromNsec),
        isNot(_privkeyHex),
      );
      expect(
        await E2ECryptoService.deriveNostrPrivkey(
          E2ECryptoService.hexToBytes(_masterKeyHex),
        ),
        _privkeyHex,
      );
    });
  });
}
