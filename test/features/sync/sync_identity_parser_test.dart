import 'dart:typed_data';

import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/domain/models/sync_identity.dart';
import 'package:bestfin/features/sync/domain/nip19.dart';
import 'package:flutter_test/flutter_test.dart';

// Vetor público da NIP-19 (nip19.md) — identidade nsec conhecida.
const _nsec = 'nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5';
const _privkeyHex =
    '67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa';
const _pubkeyHex =
    '7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e';
const _npub = 'npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg';
// HKDF-SHA256(nsec bytes, salt='bestfin-master-v1', info='master').
const _masterKeyFromNsec =
    '2bcf0047def84e0145f4bc355644fe413009673b01da06557ba2ecd6f67d62ae';

// Vetor legado capturado ANTES da raiz nsec (regressão): masterKey
// 0x00..0x1f, seu mnemônico BIP39 e a privkey derivada por HKDF.
const _legacyMasterKeyHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const _legacyMnemonic =
    'abandon amount liar amount expire adjust cage candy arch gather drum '
    'bullet absurd math era live bid rhythm alien crouch range attend '
    'journey unaware';
const _legacyPrivkeyHex =
    'ef2746716cef64e47462a37e7bb81fc8a01da5d1e0e2e9388c02c7644c32de01';
const _legacyPubkeyHex =
    '8acf2fc73487ad6665321d8f1dad02ed317e44a0c84fbb87646cea507268cd38';
const _legacyPayload =
    'BESTFIN:1:000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F';

Uint8List _bytes(String hex) => E2ECryptoService.hexToBytes(hex);

void main() {
  group('parseIdentity — nsec (raiz nova)', () {
    test('deriva privkey, pubkey, npub e masterKey do nsec', () async {
      final material = await parseIdentity(_nsec);

      expect(material.kind, SyncIdentityKind.nsec);
      expect(material.backupSecret, _nsec);
      expect(material.nostrPrivkeyHex, _privkeyHex);
      expect(material.pubkeyHex, _pubkeyHex);
      expect(material.npub, _npub);
      expect(
        E2ECryptoService.bytesToHex(material.masterKey),
        _masterKeyFromNsec,
      );
      // O QR de pareamento de uma identidade nsec é o próprio nsec.
      expect(material.pairingPayload, _nsec);
    });

    test('tolera espaços e caixa no nsec', () async {
      final material = await parseIdentity('  ${_nsec.toUpperCase()}  ');
      expect(material.nostrPrivkeyHex, _privkeyHex);
      expect(material.backupSecret, _nsec);
    });

    test(
      'nsec com checksum inválido lança FormatException sem vazar a chave',
      () async {
        final bad = '${_nsec.substring(0, _nsec.length - 1)}q';
        try {
          await parseIdentity(bad);
          fail('deveria lançar FormatException');
        } on FormatException catch (e) {
          expect(e.message, isNot(contains(_nsec.substring(0, 20))));
        }
      },
    );

    test(
      'nsec com checksum válido e escalar inválido lança FormatException',
      () async {
        // 32 bytes zero: o checksum bech32 vale, mas não existe pubkey
        // secp256k1 correspondente (o bip340 estoura TypeError).
        final zeroScalarNsec = Nip19.nsecFromPrivkeyHex('0' * 64);
        expect(isIdentityToken(zeroScalarNsec), isTrue);

        await expectLater(parseIdentity(zeroScalarNsec), throwsFormatException);
      },
    );
  });

  group('parseIdentity — legado (sem mudança de comportamento)', () {
    test('mnemônico de 24 palavras mantém privkey/pubkey/masterKey', () async {
      final material = await parseIdentity(_legacyMnemonic);

      expect(material.kind, SyncIdentityKind.legacy);
      expect(material.backupSecret, _legacyMnemonic);
      expect(
        E2ECryptoService.bytesToHex(material.masterKey),
        _legacyMasterKeyHex,
      );
      expect(material.nostrPrivkeyHex, _legacyPrivkeyHex);
      expect(material.pubkeyHex, _legacyPubkeyHex);
      // Identidade legada continua pareando pelo payload compacto do QR.
      expect(material.pairingPayload, _legacyPayload);
    });

    test('payload BESTFIN:1:<hex> produz o mesmo material', () async {
      final material = await parseIdentity(_legacyPayload);
      expect(material.kind, SyncIdentityKind.legacy);
      expect(
        E2ECryptoService.bytesToHex(material.masterKey),
        _legacyMasterKeyHex,
      );
      expect(material.nostrPrivkeyHex, _legacyPrivkeyHex);
      expect(material.pubkeyHex, _legacyPubkeyHex);
    });

    test('masterKey legada e nsec geram raízes diferentes', () async {
      final legacy = await parseIdentity(_legacyMnemonic);
      final modern = await parseIdentity(_nsec);
      expect(legacy.masterKey, isNot(modern.masterKey));
      expect(legacy.nostrPrivkeyHex, isNot(modern.nostrPrivkeyHex));
    });

    test('legacyIdentityFromMasterKey reconstrói o material', () async {
      final material = await legacyIdentityFromMasterKey(
        _bytes(_legacyMasterKeyHex),
      );
      expect(material.backupSecret, _legacyMnemonic);
      expect(material.nostrPrivkeyHex, _legacyPrivkeyHex);
      expect(material.pubkeyHex, _legacyPubkeyHex);
    });
  });

  group('generateNsecIdentity', () {
    test('gera nsec válido e o ciclo parse reproduz as chaves', () async {
      final generated = await generateNsecIdentity();

      expect(generated.kind, SyncIdentityKind.nsec);
      expect(generated.backupSecret.length, 63);
      expect(isIdentityToken(generated.backupSecret), isTrue);

      final parsed = await parseIdentity(generated.backupSecret);
      expect(parsed.nostrPrivkeyHex, generated.nostrPrivkeyHex);
      expect(parsed.pubkeyHex, generated.pubkeyHex);
      expect(parsed.masterKey, generated.masterKey);
      expect(parsed.npub, generated.npub);
    });

    test('duas identidades geradas são diferentes', () async {
      final first = await generateNsecIdentity();
      final second = await generateNsecIdentity();
      expect(first.backupSecret, isNot(second.backupSecret));
      expect(first.masterKey, isNot(second.masterKey));
    });
  });

  group('isIdentityToken', () {
    test('aceita nsec, payload e mnemônico', () {
      expect(isIdentityToken(_nsec), isTrue);
      expect(isIdentityToken(_legacyPayload), isTrue);
      expect(isIdentityToken(_legacyMnemonic), isTrue);
      expect(isIdentityToken('  $_nsec  '), isTrue);
    });

    test('rejeita conteúdo inválido', () {
      for (final bad in [
        '',
        '   ',
        'https://example.com',
        'nsec1abc',
        '${_nsec.substring(0, _nsec.length - 1)}q', // checksum
        'BESTFIN:2:zzz',
        'abandon abandon abandon',
        List.filled(24, 'abandon').join(' '), // checksum BIP39
      ]) {
        expect(isIdentityToken(bad), isFalse, reason: 'deveria rejeitar: $bad');
      }
    });
  });

  test('parseIdentity rejeita formatos desconhecidos', () async {
    for (final bad in ['', '   ', 'hello world', 'BESTFIN:2:zzz']) {
      await expectLater(parseIdentity(bad), throwsFormatException);
    }
  });
}
