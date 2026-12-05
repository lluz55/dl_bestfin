import 'dart:typed_data';

import 'package:bestfin/core/utils/text_fold.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/statement_text.dart';

/// Ordem dos campos de data do CSV.
enum CsvDateFormat {
  dmy('dd/MM/aaaa'),
  ymd('aaaa-MM-dd'),
  mdy('MM/dd/aaaa');

  const CsvDateFormat(this.label);

  final String label;
}

/// Tabela CSV já separada em linhas e colunas (texto cru).
class CsvTable {
  const CsvTable({required this.rows, required this.delimiter});

  final List<List<String>> rows;
  final String delimiter;

  int get columnCount {
    var max = 0;
    for (final row in rows) {
      if (row.length > max) max = row.length;
    }
    return max;
  }
}

/// Como as colunas do CSV viram lançamentos.
class CsvColumnMapping {
  const CsvColumnMapping({
    required this.hasHeader,
    required this.dateColumn,
    required this.descriptionColumn,
    this.amountColumn,
    this.debitColumn,
    this.creditColumn,
    this.dateFormat = CsvDateFormat.dmy,
    this.decimalSeparator = ',',
    this.invertSign = false,
  });

  final bool hasHeader;
  final int dateColumn;
  final int descriptionColumn;

  /// Coluna única de valor (negativo = despesa). Alternativa ao par
  /// [debitColumn]/[creditColumn].
  final int? amountColumn;
  final int? debitColumn;
  final int? creditColumn;
  final CsvDateFormat dateFormat;

  /// `,` ou `.`
  final String decimalSeparator;

  /// Valores positivos são despesas (ex.: CSV de fatura de cartão).
  final bool invertSign;

  bool get usesSplitColumns => amountColumn == null;

  /// Mensagem de erro (pt-BR) quando o mapeamento não permite importar.
  String? validate(int columnCount) {
    bool valid(int? column) =>
        column != null && column >= 0 && column < columnCount;
    if (!valid(dateColumn)) return 'Escolha a coluna de data.';
    if (!valid(descriptionColumn)) return 'Escolha a coluna de descrição.';
    if (amountColumn != null) {
      if (!valid(amountColumn)) return 'Escolha a coluna de valor.';
    } else if (!valid(debitColumn) && !valid(creditColumn)) {
      return 'Escolha a coluna de valor ou as de débito/crédito.';
    }
    return null;
  }

  CsvColumnMapping copyWith({
    bool? hasHeader,
    int? dateColumn,
    int? descriptionColumn,
    int? amountColumn,
    int? debitColumn,
    int? creditColumn,
    bool clearAmount = false,
    bool clearDebit = false,
    bool clearCredit = false,
    CsvDateFormat? dateFormat,
    String? decimalSeparator,
    bool? invertSign,
  }) {
    return CsvColumnMapping(
      hasHeader: hasHeader ?? this.hasHeader,
      dateColumn: dateColumn ?? this.dateColumn,
      descriptionColumn: descriptionColumn ?? this.descriptionColumn,
      amountColumn: clearAmount ? null : (amountColumn ?? this.amountColumn),
      debitColumn: clearDebit ? null : (debitColumn ?? this.debitColumn),
      creditColumn: clearCredit ? null : (creditColumn ?? this.creditColumn),
      dateFormat: dateFormat ?? this.dateFormat,
      decimalSeparator: decimalSeparator ?? this.decimalSeparator,
      invertSign: invertSign ?? this.invertSign,
    );
  }
}

/// Parser de CSV bancário com mapeamento de colunas e auto-detecção.
///
/// Diferente da importação CSV de `features/backup/` (formato próprio do
/// app): aqui o layout é o do banco, então separador, colunas, formato de
/// data e separador decimal são detectados e podem ser ajustados pelo
/// usuário antes da revisão.
class CsvStatementParser {
  const CsvStatementParser();

  /// Máximo de colunas aceitas por linha.
  static const int maxColumns = 64;

  /// Máximo de linhas lidas do arquivo (cabeçalho + lançamentos + sobra).
  static const int maxRows = kBankImportMaxEntries + 200;

  static const List<String> _delimiters = [';', ',', '\t', '|'];

  static const List<String> _dateHeaders = ['data', 'date', 'dt'];
  static const List<String> _descriptionHeaders = [
    'descricao',
    'historico',
    'lancamento',
    'description',
    'memo',
    'detalhe',
    'estabelecimento',
    'title',
    'titulo',
  ];
  static const List<String> _amountHeaders = [
    'valor',
    'amount',
    'quantia',
    'montante',
    'value',
  ];
  static const List<String> _debitHeaders = ['debito', 'debit', 'saida'];
  static const List<String> _creditHeaders = ['credito', 'credit', 'entrada'];

  CsvTable readTableFromBytes(Uint8List bytes) {
    return readTable(decodeStatementBytes(bytes));
  }

  /// Separa o texto em linhas/colunas, detectando o delimitador. Respeita
  /// campos entre aspas (inclusive com quebra de linha e `""` escapado).
  CsvTable readTable(String content) {
    final delimiter = _detectDelimiter(content);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var fieldStarted = false;

    void endField() {
      if (row.length < maxColumns) row.add(field.toString().trim());
      field.clear();
      fieldStarted = false;
    }

    void endRow() {
      endField();
      if (row.any((cell) => cell.isNotEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < content.length; i++) {
      if (rows.length >= maxRows) break;
      final char = content[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < content.length && content[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(char);
        }
        continue;
      }
      if (char == '"' && !fieldStarted) {
        inQuotes = true;
        fieldStarted = true;
      } else if (char == delimiter) {
        endField();
      } else if (char == '\n') {
        endRow();
      } else if (char == '\r') {
        // CRLF: o \n seguinte fecha a linha; CR sozinho também fecha.
        if (i + 1 >= content.length || content[i + 1] != '\n') endRow();
      } else {
        field.write(char);
        if (char != ' ') fieldStarted = true;
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) endRow();

    if (rows.isEmpty) {
      throw const BankImportException('O arquivo CSV está vazio.');
    }
    final table = CsvTable(rows: rows, delimiter: delimiter);
    if (table.columnCount < 2) {
      throw const BankImportException(
        'Não foi possível identificar as colunas do CSV.',
      );
    }
    return table;
  }

  static String _detectDelimiter(String content) {
    final lines = content
        .split(RegExp(r'\r\n|\r|\n'))
        .where((line) => line.trim().isNotEmpty)
        .take(10)
        .toList();
    var best = ';';
    var bestScore = 0;
    for (final delimiter in _delimiters) {
      var score = 0;
      for (final line in lines) {
        var inQuotes = false;
        for (var i = 0; i < line.length; i++) {
          final char = line[i];
          if (char == '"') {
            inQuotes = !inQuotes;
          } else if (!inQuotes && char == delimiter) {
            score++;
          }
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = delimiter;
      }
    }
    return best;
  }

  /// Sugere um mapeamento a partir do cabeçalho (quando existe) e do
  /// conteúdo das primeiras linhas.
  CsvColumnMapping detectMapping(CsvTable table) {
    final columnCount = table.columnCount;
    final first = table.rows.first;
    final hasHeader = !first.any(
      (cell) => _parseAnyDate(cell) != null || _looksNumeric(cell),
    );
    final sample = table.rows.skip(hasHeader ? 1 : 0).take(30).toList();

    int? byHeader(List<String> names) {
      if (!hasHeader) return null;
      // Primeiro igualdade, depois "contém", para "data" não capturar
      // "data de vencimento" antes de uma coluna chamada só "data".
      for (var i = 0; i < first.length; i++) {
        if (names.contains(foldAndCollapse(first[i]))) return i;
      }
      for (var i = 0; i < first.length; i++) {
        final header = foldAndCollapse(first[i]);
        if (names.any(header.contains)) return i;
      }
      return null;
    }

    double ratio(int column, bool Function(String) test) {
      var filled = 0;
      var hits = 0;
      for (final row in sample) {
        if (column >= row.length || row[column].isEmpty) continue;
        filled++;
        if (test(row[column])) hits++;
      }
      return filled == 0 ? 0 : hits / filled;
    }

    var dateColumn = byHeader(_dateHeaders);
    if (dateColumn == null) {
      for (var c = 0; c < columnCount; c++) {
        if (ratio(c, (cell) => _parseAnyDate(cell) != null) >= 0.8) {
          dateColumn = c;
          break;
        }
      }
    }
    dateColumn ??= 0;

    var debitColumn = byHeader(_debitHeaders);
    var creditColumn = byHeader(_creditHeaders);
    int? amountColumn = byHeader(_amountHeaders);
    if (amountColumn != null) {
      debitColumn = null;
      creditColumn = null;
    } else if (debitColumn == null && creditColumn == null) {
      // Última coluna majoritariamente numérica que não seja a de data.
      for (var c = columnCount - 1; c >= 0; c--) {
        if (c == dateColumn) continue;
        if (ratio(c, _looksNumeric) >= 0.8) {
          amountColumn = c;
          break;
        }
      }
      amountColumn ??= columnCount - 1;
    }

    var descriptionColumn = byHeader(_descriptionHeaders);
    if (descriptionColumn == null) {
      // Coluna de texto (não data, não número) com o maior tamanho médio.
      var bestLength = -1.0;
      for (var c = 0; c < columnCount; c++) {
        if (c == dateColumn ||
            c == amountColumn ||
            c == debitColumn ||
            c == creditColumn) {
          continue;
        }
        var total = 0;
        var count = 0;
        for (final row in sample) {
          if (c >= row.length) continue;
          final cell = row[c];
          if (cell.isEmpty || _looksNumeric(cell)) continue;
          if (_parseAnyDate(cell) != null) continue;
          total += cell.length;
          count++;
        }
        final average = count == 0 ? 0.0 : total / count;
        if (average > bestLength) {
          bestLength = average;
          descriptionColumn = c;
        }
      }
    }
    descriptionColumn ??= dateColumn == 0 ? 1 : 0;

    final dateCells = [
      for (final row in sample)
        if (dateColumn < row.length) row[dateColumn],
    ];
    final valueColumns = [?amountColumn, ?debitColumn, ?creditColumn];
    final amountCells = [
      for (final row in sample)
        for (final column in valueColumns)
          if (column < row.length && row[column].isNotEmpty) row[column],
    ];

    return CsvColumnMapping(
      hasHeader: hasHeader,
      dateColumn: dateColumn,
      descriptionColumn: descriptionColumn,
      amountColumn: amountColumn,
      debitColumn: debitColumn,
      creditColumn: creditColumn,
      dateFormat: _detectDateFormat(dateCells),
      decimalSeparator: _detectDecimalSeparator(amountCells),
    );
  }

  /// Converte a tabela em lançamentos segundo [mapping]. Linhas malformadas
  /// viram avisos e são ignoradas — a leitura nunca aborta por causa delas.
  BankStatementParseResult parse(
    CsvTable table,
    CsvColumnMapping mapping, {
    DateTime? now,
  }) {
    final error = mapping.validate(table.columnCount);
    if (error != null) throw BankImportException(error);

    final collector = BankStatementCollector(now: now ?? DateTime.now());
    String cell(List<String> row, int? column) =>
        column != null && column < row.length ? row[column] : '';

    for (var i = mapping.hasHeader ? 1 : 0; i < table.rows.length; i++) {
      final row = table.rows[i];
      final where = 'Linha ${i + 1}';

      int? cents;
      if (mapping.amountColumn != null) {
        final raw = cell(row, mapping.amountColumn);
        if (raw.isEmpty) {
          collector.skip(where, 'valor ausente');
          continue;
        }
        cents = parseStatementAmount(
          raw,
          decimalSeparator: mapping.decimalSeparator,
        );
      } else {
        final debitRaw = cell(row, mapping.debitColumn);
        final creditRaw = cell(row, mapping.creditColumn);
        final debit = debitRaw.isEmpty
            ? null
            : parseStatementAmount(
                debitRaw,
                decimalSeparator: mapping.decimalSeparator,
              );
        final credit = creditRaw.isEmpty
            ? null
            : parseStatementAmount(
                creditRaw,
                decimalSeparator: mapping.decimalSeparator,
              );
        if (debitRaw.isEmpty && creditRaw.isEmpty) {
          collector.skip(where, 'valor ausente');
          continue;
        }
        if (debit != null && debit != 0) {
          cents = -debit.abs();
        } else if (credit != null && credit != 0) {
          cents = credit.abs();
        } else if (debit == 0 || credit == 0) {
          cents = 0;
        }
      }
      if (cents != null && mapping.invertSign) cents = -cents;

      collector.add(
        where: where,
        date: parseDate(cell(row, mapping.dateColumn), mapping.dateFormat),
        signedCents: cents,
        description: cell(row, mapping.descriptionColumn),
      );
    }

    if (collector.entries.isEmpty && collector.skippedCount == 0) {
      throw const BankImportException('O CSV não tem linhas de lançamento.');
    }
    return collector.build(BankStatementFormat.csv);
  }

  static final RegExp _isoDate = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})',
  );
  static final RegExp _slashDate = RegExp(
    r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})(?!\d)',
  );

  /// Lê uma data no [format] informado. Aceita `/`, `-` ou `.` como
  /// separador, ano com 2 dígitos e hora depois da data (ignorada).
  static DateTime? parseDate(String raw, CsvDateFormat format) {
    final text = raw.trim();
    if (text.isEmpty || text.length > 40) return null;
    if (format == CsvDateFormat.ymd) {
      final match = _isoDate.firstMatch(text);
      if (match == null) return null;
      return buildStatementDate(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        int.parse(match.group(3)!),
      );
    }
    final match = _slashDate.firstMatch(text);
    if (match == null) return null;
    final a = int.parse(match.group(1)!);
    final b = int.parse(match.group(2)!);
    var year = int.parse(match.group(3)!);
    if (year < 100) year += 2000;
    return format == CsvDateFormat.dmy
        ? buildStatementDate(year, b, a)
        : buildStatementDate(year, a, b);
  }

  static DateTime? _parseAnyDate(String raw) {
    return parseDate(raw, CsvDateFormat.ymd) ??
        parseDate(raw, CsvDateFormat.dmy) ??
        parseDate(raw, CsvDateFormat.mdy);
  }

  static bool _looksNumeric(String raw) {
    if (!RegExp(r'\d').hasMatch(raw)) return false;
    if (_parseAnyDate(raw) != null) return false;
    return parseStatementAmount(raw) != null;
  }

  static CsvDateFormat _detectDateFormat(List<String> cells) {
    var iso = 0;
    var firstOver12 = false;
    var secondOver12 = false;
    for (final cell in cells) {
      final text = cell.trim();
      if (_isoDate.hasMatch(text)) {
        iso++;
        continue;
      }
      final match = _slashDate.firstMatch(text);
      if (match == null) continue;
      if (int.parse(match.group(1)!) > 12) firstOver12 = true;
      if (int.parse(match.group(2)!) > 12) secondOver12 = true;
    }
    if (iso > cells.length / 2) return CsvDateFormat.ymd;
    if (secondOver12 && !firstOver12) return CsvDateFormat.mdy;
    return CsvDateFormat.dmy;
  }

  static String _detectDecimalSeparator(List<String> cells) {
    var comma = 0;
    var dot = 0;
    for (final cell in cells) {
      final text = cell.trim();
      if (RegExp(r',\d{1,2}\D*$').hasMatch(text)) comma++;
      if (RegExp(r'\.\d{1,2}\D*$').hasMatch(text)) dot++;
    }
    return dot > comma ? '.' : ',';
  }
}
