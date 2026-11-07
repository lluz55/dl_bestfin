import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:bestfin/core/utils/documents_dir.dart';

void main() {
  late Directory home;

  setUp(() => home = Directory.systemTemp.createTempSync('bestfin-docs-'));
  tearDown(() => home.deleteSync(recursive: true));

  Directory makeDir(String name) =>
      Directory(p.join(home.path, name))..createSync(recursive: true);

  void writeDb(Directory dir, {int bytes = 512}) {
    File(
      p.join(dir.path, 'bestfin.sqlite'),
    ).writeAsBytesSync(List<int>.filled(bytes, 0));
  }

  group('resolveLinuxDocumentsDir', () {
    test('XDG_DOCUMENTS_DIR existente tem precedência', () {
      final xdg = makeDir('Documentos XDG');
      makeDir('Documents');
      expect(
        resolveLinuxDocumentsDir(
          home: home.path,
          environment: {
            'HOME': home.path,
            'XDG_DOCUMENTS_DIR': xdg.path,
          },
        ).path,
        xdg.path,
      );
    });

    test('XDG_DOCUMENTS_DIR relativo ou inexistente é ignorado', () {
      final docs = makeDir('Documents');
      for (final value in ['Documents', '/nao/existe/em/lugar/nenhum']) {
        expect(
          resolveLinuxDocumentsDir(
            home: home.path,
            environment: {'HOME': home.path, 'XDG_DOCUMENTS_DIR': value},
          ).path,
          docs.path,
          reason: 'XDG_DOCUMENTS_DIR=$value',
        );
      }
    });

    test('prefere a pasta que já tem banco', () {
      makeDir('Documents');
      final documentos = makeDir('Documentos');
      writeDb(documentos);
      expect(
        resolveLinuxDocumentsDir(
          home: home.path,
          environment: {'HOME': home.path},
        ).path,
        documentos.path,
      );
    });

    test('sem banco em nenhuma, escolhe Documents (mesma ordem da GUI)', () {
      makeDir('Documentos');
      final docs = makeDir('Documents');
      expect(
        resolveLinuxDocumentsDir(
          home: home.path,
          environment: {'HOME': home.path},
        ).path,
        docs.path,
      );
    });

    test('sem pastas convencionais cria o fallback sob ~/.local/share', () {
      final resolved = resolveLinuxDocumentsDir(
        home: home.path,
        environment: {'HOME': home.path},
      );
      expect(
        resolved.path,
        p.join(home.path, '.local', 'share', 'bestfin', 'documents'),
      );
      expect(resolved.existsSync(), isTrue);
    });
  });
}
