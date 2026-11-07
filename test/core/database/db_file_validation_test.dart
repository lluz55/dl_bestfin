import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/core/database/db_file_validation.dart';

Uint8List _sqliteHeader({int pageSize = 4096}) {
  final header = Uint8List(100);
  header.setRange(0, sqliteMagicHeader.length, sqliteMagicHeader.codeUnits);
  header[16] = (pageSize >> 8) & 0xFF;
  header[17] = pageSize & 0xFF;
  return header;
}

File _write(Directory dir, String name, List<int> bytes) =>
    File('${dir.path}/$name')..writeAsBytesSync(bytes);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('dbfile-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('inspectSqliteFile', () {
    test('arquivo ausente → missing', () {
      expect(
        inspectSqliteFile(File('${tmp.path}/nao-existe.sqlite')),
        SqliteFileState.missing,
      );
    });

    test('arquivo vazio → empty (drift cria o schema)', () {
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', const [])),
        SqliteFileState.empty,
      );
    });

    test('header mágico + zeros (105 bytes) → notADatabase', () {
      // Reproduz o arquivo que estourava `SqliteException(26)` no
      // `PRAGMA journal_mode = WAL`: magic correto, page size zerado e lixo
      // no fim.
      final bytes = <int>[
        ...sqliteMagicHeader.codeUnits,
        ...List<int>.filled(84, 0),
        ...'OLDER'.codeUnits,
      ];
      expect(bytes.length, 105);
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', bytes)),
        SqliteFileState.notADatabase,
      );
    });

    test('header válido, page size 4096 → valid', () {
      final bytes = <int>[
        ..._sqliteHeader(),
        ...List<int>.filled(4096 - 100, 0),
      ];
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', bytes)),
        SqliteFileState.valid,
      );
    });

    test('page size 65536 (codificado como 1) → valid', () {
      final bytes = <int>[
        ..._sqliteHeader(pageSize: 1),
        ...List<int>.filled(512 - 100, 0),
      ];
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', bytes)),
        SqliteFileState.valid,
      );
    });

    test('page size não potência de 2 → notADatabase', () {
      final bytes = <int>[
        ..._sqliteHeader(pageSize: 1000),
        ...List<int>.filled(900, 0),
      ];
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', bytes)),
        SqliteFileState.notADatabase,
      );
    });

    test('page size abaixo do mínimo → notADatabase', () {
      final bytes = <int>[
        ..._sqliteHeader(pageSize: 256),
        ...List<int>.filled(512 - 100, 0),
      ];
      expect(
        inspectSqliteFile(_write(tmp, 'bestfin.sqlite', bytes)),
        SqliteFileState.notADatabase,
      );
    });

    test('conteúdo opaco ≥512 bytes: inválido em texto claro, válido se '
        'allowEncrypted (SQLCipher no mobile)', () {
      final bytes = List<int>.filled(1024, 0xAB);
      final file = _write(tmp, 'bestfin.sqlite', bytes);
      expect(inspectSqliteFile(file), SqliteFileState.notADatabase);
      expect(
        inspectSqliteFile(file, allowEncrypted: true),
        SqliteFileState.valid,
      );
    });
  });

  group('inspectSqliteBytes (restauração de backup)', () {
    test('arquivo truncado com magic + zeros → notADatabase', () {
      final bytes = <int>[
        ...sqliteMagicHeader.codeUnits,
        ...List<int>.filled(84, 0),
        ...'OLDER'.codeUnits,
      ];
      expect(inspectSqliteBytes(bytes), SqliteFileState.notADatabase);
    });

    test('conteúdo vazio → notADatabase', () {
      expect(inspectSqliteBytes(const <int>[]), SqliteFileState.notADatabase);
    });

    test('banco válido em memória → valid', () {
      final bytes = <int>[
        ..._sqliteHeader(),
        ...List<int>.filled(4096 - 100, 0),
      ];
      expect(inspectSqliteBytes(bytes), SqliteFileState.valid);
    });
  });

  group('quarantineInvalidDatabase', () {
    test('renomeia para .corrupt-<timestamp> e descarta -wal/-shm', () {
      final db = _write(tmp, 'bestfin.sqlite', const [1, 2, 3]);
      File('${db.path}-wal').writeAsStringSync('wal');
      File('${db.path}-shm').writeAsStringSync('shm');

      final moved = quarantineInvalidDatabase(db.path);

      expect(moved, isNotNull);
      expect(moved!.path, contains('.corrupt-'));
      expect(File(moved.path).readAsBytesSync(), const [1, 2, 3]);
      expect(db.existsSync(), isFalse);
      expect(File('${db.path}-wal').existsSync(), isFalse);
      expect(File('${db.path}-shm').existsSync(), isFalse);
    });

    test('arquivo inexistente → null', () {
      expect(
        quarantineInvalidDatabase('${tmp.path}/nao-existe.sqlite'),
        isNull,
      );
    });
  });
}
