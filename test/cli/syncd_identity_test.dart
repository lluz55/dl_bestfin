import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/cli/syncd_identity.dart';

void main() {
  group('parseKeyFileFromExecStart', () {
    test('formas aceitas', () {
      expect(
        parseKeyFileFromExecStart(
          '/nix/store/x/bin/xvfb-run -a /nix/store/y/bin/bestfin syncd '
          '--db /var/lib/bestfin-syncd/bestfin.sqlite '
          '--key-file /run/secrets/nostr/dl-bestfin-syncd',
        ),
        '/run/secrets/nostr/dl-bestfin-syncd',
      );
      expect(
        parseKeyFileFromExecStart('/bin/bestfin syncd --key-file=/tmp/a.key'),
        '/tmp/a.key',
      );
      expect(
        parseKeyFileFromExecStart('/bin/bestfin syncd --key-file "/tmp/b c.key"'),
        '/tmp/b c.key',
      );
      expect(
        parseKeyFileFromExecStart("/bin/bestfin syncd --key-file '/tmp/q.key'"),
        '/tmp/q.key',
      );
    });

    test('sem --key-file → null', () {
      expect(parseKeyFileFromExecStart('/bin/bestfin syncd --db /x'), isNull);
      expect(parseKeyFileFromExecStart(''), isNull);
    });
  });

  group('discoverSyncdKeyFile', () {
    test('usa o caminho da unit quando legível', () async {
      final found = await discoverSyncdKeyFile(
        run: (args) async {
          expect(args, contains('bestfin-syncd.service'));
          return 'ExecStart=/bin/bestfin syncd --key-file /run/secrets/meu.key';
        },
        readable: (path) => path == '/run/secrets/meu.key',
      );
      expect(found, '/run/secrets/meu.key');
    });

    test('cai no caminho padrão do sops-nix quando a unit não ajuda', () async {
      final found = await discoverSyncdKeyFile(
        run: (args) async => null,
        readable: (path) => path == defaultSyncdKeyFile,
      );
      expect(found, defaultSyncdKeyFile);
    });

    test('null quando nada é legível', () async {
      final found = await discoverSyncdKeyFile(
        run: (args) async => 'ExecStart=/bin/bestfin syncd --key-file /tmp/x',
        readable: (path) => false,
      );
      expect(found, isNull);
    });

    test('ignora caminho da unit sem permissão e usa o padrão', () async {
      final found = await discoverSyncdKeyFile(
        run: (args) async =>
            'ExecStart=/bin/bestfin syncd --key-file /run/secrets/sem-acesso',
        readable: (path) => path == defaultSyncdKeyFile,
      );
      expect(found, defaultSyncdKeyFile);
    });

    test('lookup reporta arquivo existente porém ilegível', () async {
      final tmp = Directory.systemTemp.createTempSync('bestfin-unreadable-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File('${tmp.path}/k.key')..writeAsStringSync('nsec1x');

      final lookup = await lookupSyncdIdentity(
        run: (args) async => 'ExecStart=/bin/bestfin syncd --key-file ${file.path}',
        readable: (path) => false,
      );

      expect(lookup.path, isNull);
      expect(lookup.unreadablePath, file.path);
      expect(lookup.unitFound, isTrue);
    });
  });

  group('isReadable', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('bestfin-readable-'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('arquivo existente legível → true; inexistente → false', () {
      final file = File('${tmp.path}/k.key')..writeAsStringSync('x');
      expect(isReadable(file.path), isTrue);
      expect(isReadable('${tmp.path}/nao-existe.key'), isFalse);
    });
  });
}
