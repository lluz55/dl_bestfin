import 'package:bestfin/features/sync/domain/nip19.dart';
import 'package:flutter_test/flutter_test.dart';

// Vetores públicos da NIP-19 (nip19.md): nunca usados em produção.
const _privkeyHex =
    '67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa';
const _nsec = 'nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5';
const _pubkeyHex =
    '7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e';
const _npub = 'npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg';

void main() {
  group('Nip19', () {
    test('privkey hex ↔ nsec round-trip (vetor NIP-19)', () {
      expect(Nip19.nsecFromPrivkeyHex(_privkeyHex), _nsec);
      expect(Nip19.privkeyHexFromNsec(_nsec), _privkeyHex);
      expect(Nip19.nsecToPrivkeyBytes(_nsec).length, 32);
    });

    test('pubkey hex ↔ npub (vetor NIP-19)', () {
      expect(Nip19.npubFromPubkeyHex(_pubkeyHex), _npub);
      expect(Nip19.pubkeyHexFromNpub(_npub), _pubkeyHex);
    });

    test('nsec tem 63 chars e prefixo nsec1', () {
      expect(_nsec.length, 63);
      expect(Nip19.looksLikeNsec(_nsec), isTrue);
      expect(Nip19.looksLikeNsec(_privkeyHex), isFalse);
    });

    test('rejeita checksum inválido', () {
      // Último caractere do checksum trocado — mesma carga útil, checksum
      // errado.
      final bad = '${_nsec.substring(0, _nsec.length - 1)}q';
      expect(bad, isNot(_nsec));
      expect(() => Nip19.nsecToPrivkeyBytes(bad), throwsFormatException);
      expect(
        () =>
            Nip19.pubkeyHexFromNpub('${_npub.substring(0, _npub.length - 1)}q'),
        throwsFormatException,
      );
    });

    test('rejeita tamanho, charset e HRP errados', () {
      for (final bad in [
        '',
        'nsec1',
        'nsec1abc',
        _nsec.substring(0, 62),
        '${_nsec}b', // 64 chars
        _nsec.replaceRange(10, 11, 'b'), // 'b' não existe no alfabeto bech32
        _npub, // npub não é nsec
        _privkeyHex, // hex não é nsec
      ]) {
        expect(
          () => Nip19.nsecToPrivkeyBytes(bad),
          throwsFormatException,
          reason: 'deveria rejeitar: $bad',
        );
      }
    });

    test('rejeita hex inválido ao codificar', () {
      expect(() => Nip19.nsecFromPrivkeyHex(''), throwsFormatException);
      expect(() => Nip19.nsecFromPrivkeyHex('ab' * 31), throwsFormatException);
      expect(() => Nip19.npubFromPubkeyHex('zz' * 32), throwsFormatException);
    });
  });
}
