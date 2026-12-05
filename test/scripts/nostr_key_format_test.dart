import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter_test/flutter_test.dart';

// scripts/ is not part of the `bestfin` package, so a package import is
// impossible; a relative import from test/ is used instead.
// ignore: always_use_package_imports
import '../../scripts/src/nostr_key_format.dart';

void main() {
  final n = Nostr()..disableLogs();
  final pair = n.keys.generateKeyPair();
  final hex = pair.private.toLowerCase();

  group('toHex', () {
    test('hex minúsculo é devolvido igual', () {
      expect(toHex(hex), hex);
    });

    test('hex maiúsculo é devolvido em minúsculas', () {
      expect(toHex(hex.toUpperCase()), hex);
    });

    test('quebra de linha no fim é ignorada', () {
      expect(toHex('$hex\n'), hex);
    });

    test('nsec válido é decodificado', () {
      final nsec = n.bech32.encodePrivateKeyToNsec(hex);
      expect(toHex(nsec), hex);
    });

    test('entrada inválida não vaza no erro', () {
      final bad = '0x$hex';
      try {
        toHex(bad);
        fail('deveria lançar');
      } on ArgumentError catch (e) {
        expect(e.toString(), isNot(contains(hex)));
        expect(e.toString(), isNot(contains(bad)));
        expect(e.toString(), contains('Formato de chave inválido'));
      }
    });
  });
}
