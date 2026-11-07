import 'dart:io';

/// Assinatura de todo arquivo SQLite em texto claro (16 bytes).
const sqliteMagicHeader = 'SQLite format 3\u0000';

/// Menor tamanho possível de um banco: header de 100 bytes + uma página de
/// 512. Arquivos menores são lixo/truncados, nunca um SQLite válido.
const sqliteMinFileSize = 512;

/// Estado de um arquivo de banco antes de abri-lo.
enum SqliteFileState {
  /// Não existe — o drift cria do zero.
  missing,

  /// Existe e está vazio (0 byte) — o drift também cria o schema.
  empty,

  /// Header válido (texto claro) ou, com `allowEncrypted`, conteúdo opaco
  /// provavelmente cifrado com SQLCipher.
  valid,

  /// Arquivo truncado/lixo. Abrir gera
  /// `SqliteException(26): file is not a database` no primeiro acesso à
  /// página 1 — no app, o `PRAGMA journal_mode = WAL` do `beforeOpen`.
  notADatabase,
}

/// Inspeciona [file] sem abri-lo como banco.
///
/// [allowEncrypted] pula a checagem da assinatura quando o conteúdo não é
/// reconhecido como texto claro — usado no mobile, onde o banco é cifrado com
/// SQLCipher e os primeiros bytes são aleatórios. O tamanho mínimo continua
/// sendo validado nos dois casos.
SqliteFileState inspectSqliteFile(File file, {bool allowEncrypted = false}) {
  if (!file.existsSync()) return SqliteFileState.missing;
  final length = file.lengthSync();
  if (length == 0) return SqliteFileState.empty;
  if (length < sqliteMinFileSize) return SqliteFileState.notADatabase;

  RandomAccessFile raf;
  try {
    raf = file.openSync();
  } on FileSystemException {
    return SqliteFileState.notADatabase;
  }
  try {
    final header = raf.readSync(100);
    if (header.length < 100) return SqliteFileState.notADatabase;
    return _stateFromHeader(header, allowEncrypted: allowEncrypted);
  } on FileSystemException {
    return SqliteFileState.notADatabase;
  } finally {
    try {
      raf.closeSync();
    } on FileSystemException {
      // Inacessível ao fechar: o estado lido acima já é suficiente.
    }
  }
}

/// Mesma validação de [inspectSqliteFile], para conteúdo já em memória —
/// usado pelos fluxos de restauração de backup, que validam o arquivo antes de
/// sobrescrever o banco ativo.
SqliteFileState inspectSqliteBytes(
  List<int> bytes, {
  bool allowEncrypted = false,
}) {
  if (bytes.isEmpty) return SqliteFileState.notADatabase;
  if (bytes.length < sqliteMinFileSize) return SqliteFileState.notADatabase;
  return _stateFromHeader(
    bytes.sublist(0, 100),
    allowEncrypted: allowEncrypted,
  );
}

SqliteFileState _stateFromHeader(
  List<int> header, {
  required bool allowEncrypted,
}) {
  if (!_matchesMagic(header)) {
    return allowEncrypted
        ? SqliteFileState.valid
        : SqliteFileState.notADatabase;
  }
  return _hasSanePageSize(header)
      ? SqliteFileState.valid
      : SqliteFileState.notADatabase;
}

bool _matchesMagic(List<int> header) {
  for (var i = 0; i < sqliteMagicHeader.length; i++) {
    if (header[i] != sqliteMagicHeader.codeUnitAt(i)) return false;
  }
  return true;
}

/// O page size fica nos bytes 16-17 (big-endian) e `1` representa 65536.
/// Valores fora de 512..32768 (potência de 2) indicam header corrompido — é
/// exatamente o caso do arquivo truncado que zerava esses bytes e estourava o
/// erro 26 no `PRAGMA journal_mode`.
bool _hasSanePageSize(List<int> header) {
  final pageSize = (header[16] << 8) | header[17];
  if (pageSize == 1) return true; // 65536
  if (pageSize < sqliteMinFileSize || pageSize > 32768) return false;
  return (pageSize & (pageSize - 1)) == 0;
}

/// Move um banco inválido para `<path>.corrupt-<timestamp>` e descarta os
/// journals (`-wal`/`-shm`), que não valem para o banco novo.
///
/// Preserva o arquivo original para inspeção/recuperação manual; retorna o
/// destino, ou `null` se não foi possível mover (ex.: permissão).
File? quarantineInvalidDatabase(String path) {
  final file = File(path);
  if (!file.existsSync()) return null;
  final target = File('$path.corrupt-${_timestamp()}');
  try {
    file.renameSync(target.path);
  } on FileSystemException {
    return null;
  }
  for (final suffix in const ['-wal', '-shm']) {
    final journal = File('$path$suffix');
    if (!journal.existsSync()) continue;
    try {
      journal.deleteSync();
    } on FileSystemException {
      // Journal preso: o banco novo é criado mesmo assim.
    }
  }
  return target;
}

String _timestamp() {
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}T'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
}
