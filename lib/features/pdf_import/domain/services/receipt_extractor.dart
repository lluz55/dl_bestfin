import 'package:bestfin/features/pdf_import/data/parsers/pdf_bank_parser.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';

/// Extrator genérico de comprovantes a partir de um [RecognizedDocument].
///
/// Dart puro: sem Flutter, sem I/O e sem acesso à rede. O resultado é sempre
/// marcado com [ImportOrigin.ocr] e com os campos de baixa confiança que a
/// tela de revisão deve destacar.
class ReceiptExtractor {
  const ReceiptExtractor({DateTime Function()? clock}) : _clock = clock;

  final DateTime Function()? _clock;

  DateTime get _now => (_clock ?? DateTime.now)();

  /// Extrai uma única transação do documento. Retorna `null` quando o texto
  /// não contém nem valor nem data reconhecíveis.
  PdfParsedTransaction? extract(RecognizedDocument document) {
    final sourceLines = document.lines
        .where((line) => line.text.trim().isNotEmpty)
        .toList(growable: false);
    if (sourceLines.isEmpty) return null;

    final lines = <_ReceiptLine>[
      for (final line in sourceLines) _ReceiptLine.from(line),
    ];

    final amount = _extractAmount(lines);
    final dateResult = _extractDate(lines);

    final hasAmount = amount.cents != null;
    final hasDate = dateResult.date != null;
    // Sem valor e sem data válida não é comprovante.
    if (!hasAmount && !hasDate) return null;

    final today = _dateOnly(_now);
    final date = dateResult.date ?? today;
    final amountCents = amount.cents ?? 0;

    final lowConfidence = <ReceiptField>{};
    if (!hasAmount || amount.lowConfidence || amountCents == 0) {
      lowConfidence.add(ReceiptField.amount);
    }
    if (dateResult.date == null || dateResult.lowConfidence) {
      lowConfidence.add(ReceiptField.date);
    }

    final typeResult = _extractType(lines);
    if (typeResult.lowConfidence) {
      lowConfidence.add(ReceiptField.type);
    }

    final counterparty = _extractCounterparty(lines, typeResult.type);
    if (counterparty != null && typeResult.lowConfidence) {
      lowConfidence.add(ReceiptField.counterparty);
    }

    final institution = _detectInstitution(lines);
    final receiptId = _extractReceiptId(lines);
    final description = _buildDescription(
      type: typeResult.type,
      counterparty: counterparty,
      foldedText: lines.map((line) => line.folded).join(' '),
    );

    return PdfParsedTransaction(
      date: date,
      description: description,
      amountCents: amountCents,
      type: typeResult.type,
      accountName: '',
      institution: institution,
      origin: ImportOrigin.ocr,
      counterparty: counterparty,
      receiptId: receiptId,
      lowConfidence: lowConfidence,
      selected: amountCents > 0,
    );
  }

  // ── Valor ───────────────────────────────────────────────────────────

  _AmountResult _extractAmount(List<_ReceiptLine> lines) {
    final candidates = <_AmountCandidate>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final previous = i > 0 ? lines[i - 1] : null;

      for (final match in _amountTokenRe.allMatches(line.normalized)) {
        final cents = _parseAmountToken(match.group(1)!);
        if (cents == null) continue;

        final label = _amountLabelFor(line, previous, match.start);
        final hasValueLabel =
            label != null && _valueLabels.contains(label.hit.label);
        final ignored =
            label != null && _ignoredAmountLabels.contains(label.hit.label);
        final hasCurrency = RegExp(
          r'R\$\s*$',
        ).hasMatch(line.normalized.substring(0, match.start));

        // Número sem R$ só interessa quando há rótulo de valor na mesma linha
        // ou na linha logo acima.
        if (!hasCurrency && !hasValueLabel) continue;

        candidates.add(
          _AmountCandidate(
            cents: cents,
            height: line.height,
            hasValueLabel: hasValueLabel,
            ignored: ignored,
          ),
        );
      }
    }

    final viable = candidates.where((candidate) => !candidate.ignored).toList();
    if (viable.isEmpty) {
      return const _AmountResult(null, lowConfidence: true);
    }

    final labeled = viable
        .where((candidate) => candidate.hasValueLabel)
        .toList();
    final pool = labeled.isNotEmpty ? labeled : viable;
    final maxHeight = pool
        .map((candidate) => candidate.height)
        .reduce((a, b) => a > b ? a : b);
    final tallest = pool
        .where((candidate) => (candidate.height - maxHeight).abs() < 0.5)
        .toList();

    var lowConfidence = false;
    if (labeled.isNotEmpty) {
      final distinctValues = labeled
          .map((candidate) => candidate.cents)
          .toSet();
      if (distinctValues.length > 1) lowConfidence = true;
    } else if (tallest.length > 1) {
      // Sem rótulo e sem destaque único: caiu no critério "primeiro".
      lowConfidence = true;
    }

    final chosen = tallest.first;
    if (chosen.cents == 0) lowConfidence = true;
    return _AmountResult(chosen.cents, lowConfidence: lowConfidence);
  }

  int? _parseAmountToken(String token) {
    var value = token.replaceAll(RegExp(r'\s+'), '');
    value = _fixNumeric(value);
    if (!RegExp(r'^\d[\d.]*,\d{2}$').hasMatch(value)) return null;
    return PdfBankParser.parseAmountCents(value);
  }

  _LabelContext? _amountLabelFor(
    _ReceiptLine line,
    _ReceiptLine? previous,
    int tokenStart,
  ) {
    final sameBefore = _lastLabelBefore(
      line.foldedKeepLength,
      tokenStart,
      _amountLabels,
    );
    if (sameBefore != null) return _LabelContext(sameBefore);
    if (previous != null) {
      final previousLabel = _lastLabelIn(
        previous.foldedKeepLength,
        _amountLabels,
      );
      if (previousLabel != null) return _LabelContext(previousLabel);
    }
    final sameAny = _lastLabelIn(line.foldedKeepLength, _amountLabels);
    return sameAny == null ? null : _LabelContext(sameAny);
  }

  // ── Data e hora ─────────────────────────────────────────────────────

  _DateResult _extractDate(List<_ReceiptLine> lines) {
    final candidates = <_DateCandidate>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final previous = i > 0 ? lines[i - 1] : null;

      final matches = <_RawDateMatch>[
        ..._numericDateMatches(line),
        ..._namedDateMatches(line),
      ]..sort((a, b) => a.start.compareTo(b.start));

      for (final match in matches) {
        final label = _dateLabelFor(line, previous, match.start);
        if (label != null && _ignoredDateLabels.contains(label.hit.label)) {
          // Vencimento, agendamento e nascimento não são a data do
          // comprovante.
          continue;
        }

        candidates.add(
          _DateCandidate(
            lineIndex: i,
            date: match.date,
            hasLabel: label != null,
          ),
        );
      }
    }

    final valid = candidates
        .where((candidate) => candidate.date != null)
        .toList();
    if (valid.isEmpty) {
      return const _DateResult(null, lowConfidence: true);
    }

    final labeled = valid.where((candidate) => candidate.hasLabel).toList();
    final chosen = labeled.isNotEmpty ? labeled.first : valid.first;
    final time = _extractTime(lines, chosen.lineIndex);

    var date = chosen.date!;
    if (time != null) {
      date = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
        time.second,
      );
    }

    return _DateResult(date, lowConfidence: false);
  }

  List<_RawDateMatch> _numericDateMatches(_ReceiptLine line) {
    final matches = <_RawDateMatch>[];
    for (final match in _numericDateRe.allMatches(line.normalized)) {
      if (match.start > 0 &&
          _isOcrNumericChar(line.normalized[match.start - 1])) {
        // Evita casar o meio de um número maior (ex.: ISO 2024-03-10).
        continue;
      }
      if (match.end < line.normalized.length &&
          _isOcrNumericChar(line.normalized[match.end])) {
        continue;
      }

      matches.add(
        _RawDateMatch(
          match.start,
          _buildNumericDate(match.group(1)!, match.group(3)!, match.group(5)!),
        ),
      );
    }
    return matches;
  }

  List<_RawDateMatch> _namedDateMatches(_ReceiptLine line) {
    final matches = <_RawDateMatch>[];
    for (final match in _namedDateRe.allMatches(line.normalized)) {
      if (match.start > 0 && _isAsciiAlnum(line.normalized[match.start - 1])) {
        continue;
      }
      if (match.end < line.normalized.length &&
          _isAsciiAlnum(line.normalized[match.end])) {
        continue;
      }

      matches.add(
        _RawDateMatch(
          match.start,
          _buildNamedDate(match.group(1)!, match.group(2)!, match.group(3)!),
        ),
      );
    }
    return matches;
  }

  DateTime? _buildNumericDate(String dayRaw, String monthRaw, String yearRaw) {
    final day = int.tryParse(_fixNumeric(dayRaw));
    final month = int.tryParse(_fixNumeric(monthRaw));
    var year = int.tryParse(_fixNumeric(yearRaw));
    if (day == null || month == null || year == null) return null;
    if (year < 100) year += 2000;
    return _validateDate(year, month, day);
  }

  DateTime? _buildNamedDate(String dayRaw, String monthRaw, String yearRaw) {
    final day = int.tryParse(_fixNumeric(dayRaw));
    final month = _monthFromName(monthRaw);
    final year = int.tryParse(_fixNumeric(yearRaw));
    if (day == null || month == null || year == null) return null;
    return _validateDate(year, month, day);
  }

  DateTime? _validateDate(int year, int month, int day) {
    if (year < 2000 || month < 1 || month > 12) return null;
    if (day < 1 || day > _daysInMonth(year, month)) return null;

    final date = DateTime(year, month, day);
    final today = _dateOnly(_now);
    final limit = DateTime(today.year, today.month, today.day + 1);
    if (date.isAfter(limit)) return null;
    return date;
  }

  _LabelContext? _dateLabelFor(
    _ReceiptLine line,
    _ReceiptLine? previous,
    int tokenStart,
  ) {
    final sameBefore = _lastLabelBefore(
      line.foldedKeepLength,
      tokenStart,
      _dateLabels,
    );
    if (sameBefore != null) return _LabelContext(sameBefore);
    if (previous != null) {
      final previousLabel = _lastLabelIn(
        previous.foldedKeepLength,
        _dateLabels,
      );
      if (previousLabel != null) return _LabelContext(previousLabel);
    }
    final sameAny = _lastLabelIn(line.foldedKeepLength, _dateLabels);
    return sameAny == null ? null : _LabelContext(sameAny);
  }

  _Time? _extractTime(List<_ReceiptLine> lines, int dateLineIndex) {
    for (
      var i = dateLineIndex;
      i <= dateLineIndex + 1 && i < lines.length;
      i++
    ) {
      for (final match in _timeRe.allMatches(lines[i].normalized)) {
        final hour = int.tryParse(_fixNumeric(match.group(1)!));
        final minute = int.tryParse(_fixNumeric(match.group(2)!));
        final second = match.group(3) == null
            ? 0
            : int.tryParse(_fixNumeric(match.group(3)!));
        if (hour == null ||
            minute == null ||
            second == null ||
            hour > 23 ||
            minute > 59 ||
            second > 59) {
          continue;
        }
        return _Time(hour, minute, second);
      }
    }
    return null;
  }

  // ── Tipo ────────────────────────────────────────────────────────────

  _TypeResult _extractType(List<_ReceiptLine> lines) {
    final folded = lines.map((line) => line.folded).join(' ');
    final isExpense = _expensePhrases.any(
      (phrase) => _containsPhrase(folded, phrase),
    );
    final isIncome = _incomePhrases.any(
      (phrase) => _containsPhrase(folded, phrase),
    );

    if (isExpense == isIncome) {
      return const _TypeResult('expense', lowConfidence: true);
    }
    return _TypeResult(isExpense ? 'expense' : 'income', lowConfidence: false);
  }

  // ── Favorecido / pagador ────────────────────────────────────────────

  String? _extractCounterparty(List<_ReceiptLine> lines, String type) {
    final labels = type == 'income'
        ? _incomeCounterpartyLabels
        : _expenseCounterpartyLabels;

    for (var i = 0; i < lines.length; i++) {
      final start = _findBlockStart(lines[i], labels);
      if (start == null) continue;

      final entries = _collectBlock(lines, i, start);
      final name = _pickCounterpartyName(entries);
      if (name != null) return name;
    }
    return null;
  }

  _BlockStart? _findBlockStart(_ReceiptLine line, List<String> labels) {
    for (final label in labels) {
      final end = _findLabelIndex(line.foldedKeepLength, label);
      if (end == null) continue;
      final prefix = line.foldedKeepLength.substring(0, end - label.length);
      if (prefix.trim().isEmpty) return _BlockStart(end);
    }
    return null;
  }

  List<_BlockEntry> _collectBlock(
    List<_ReceiptLine> lines,
    int startIndex,
    _BlockStart start,
  ) {
    final entries = <_BlockEntry>[];
    final startLine = lines[startIndex];

    final nameEnd = _findLabelIndex(startLine.foldedKeepLength, 'nome');
    if (nameEnd != null) {
      entries.add(
        _BlockEntry(
          explicitName: true,
          text: _remainder(startLine.original, nameEnd),
        ),
      );
    } else {
      final text = _remainder(startLine.original, start.labelEnd);
      if (text.isNotEmpty) {
        entries.add(_BlockEntry(explicitName: false, text: text));
      }
    }

    var index = startIndex + 1;
    var scanned = 0;
    while (index < lines.length && scanned < 8) {
      final line = lines[index];
      if (line.original.trim().isEmpty) break;

      final folded = line.foldedKeepLength;
      final nameEnd = _findLabelIndex(folded, 'nome');
      if (nameEnd != null) {
        var text = _remainder(line.original, nameEnd);
        if (text.isEmpty && index + 1 < lines.length) {
          final next = lines[index + 1];
          if (!_startsWithAnyLabel(
            next.foldedKeepLength,
            _counterpartyStopLabels,
          )) {
            text = next.original;
            index++;
          }
        }
        entries.add(_BlockEntry(explicitName: true, text: text));
        index++;
        scanned++;
        continue;
      }

      if (_startsWithAnyLabel(folded, _counterpartyStopLabels)) break;

      entries.add(_BlockEntry(explicitName: false, text: line.original));
      index++;
      scanned++;
    }

    return entries;
  }

  String? _pickCounterpartyName(List<_BlockEntry> entries) {
    for (final entry in entries.where((entry) => entry.explicitName)) {
      final name = _cleanCounterpartyName(entry.text);
      if (name != null) return name;
    }
    for (final entry in entries) {
      final name = _cleanCounterpartyName(entry.text);
      if (name != null) return name;
    }
    return null;
  }

  String? _cleanCounterpartyName(String raw) {
    var value = raw;
    value = value.replaceAll(
      RegExp(r'\b(?:cpf|cnpj)\b\s*[:\-]?\s*', caseSensitive: false),
      ' ',
    );
    value = value.replaceAll(_documentNumberRe, ' ');
    value = value.replaceFirst(RegExp(r'^\s*[\-–—:]+\s*'), '');
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (value.isEmpty) return null;

    final folded = _fold(value);
    if (folded.isEmpty || !RegExp(r'[a-z]').hasMatch(folded)) return null;
    if (_containsAnyLabel(folded, _nameNoiseLabels)) return null;
    if (_detectInstitutionInText(folded) != null) return null;
    if (_hasNumericDate(value)) return null;
    if (_namedDateRe.hasMatch(value)) return null;
    if (_amountTokenRe.hasMatch(value)) return null;

    if (value.length > 80) value = value.substring(0, 80).trim();
    return value.isEmpty ? null : value;
  }

  // ── Instituição ─────────────────────────────────────────────────────

  String _detectInstitution(List<_ReceiptLine> lines) {
    final headerLength = lines.length < 6 ? lines.length : 6;
    for (var i = 0; i < headerLength; i++) {
      final institution = _detectInstitutionInText(lines[i].folded);
      if (institution != null) return institution;
    }
    return '';
  }

  String? _detectInstitutionInText(String foldedText) {
    for (final entry in _institutionNames.entries) {
      if (_containsPhrase(foldedText, entry.key)) return entry.value;
    }
    return null;
  }

  // ── Identificador ───────────────────────────────────────────────────

  String? _extractReceiptId(List<_ReceiptLine> lines) {
    final joined = lines.map((line) => line.normalized).join('\n');
    final pixMatch = _pixIdRe.firstMatch(joined);
    if (pixMatch != null) {
      final ispb = _fixNumeric(
        pixMatch.group(2)!.replaceAll(RegExp(r'[^0-9OoIlSB]'), ''),
      );
      final timestamp = _fixNumeric(
        pixMatch.group(3)!.replaceAll(RegExp(r'[^0-9OoIlSB]'), ''),
      );
      final suffix = pixMatch
          .group(4)!
          .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
          .toUpperCase();
      final candidate = '${pixMatch.group(1)!}$ispb$timestamp$suffix'
          .toUpperCase();
      if (candidate.length == 32 &&
          RegExp(r'^[ED][0-9]{20}[0-9A-Za-z]{11}$').hasMatch(candidate)) {
        return candidate;
      }
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final label in _authenticationLabels) {
        final end = _findLabelIndex(line.foldedKeepLength, label);
        if (end == null) continue;

        final rest = _remainder(line.original, end);
        final fromLine = _extractAlphanumericToken(rest, requireDigit: false);
        if (fromLine != null) return fromLine;

        if (i + 1 < lines.length) {
          final fromNext = _extractAlphanumericToken(lines[i + 1].normalized);
          if (fromNext != null) return fromNext;
        }
      }
    }

    return null;
  }

  String? _extractAlphanumericToken(String text, {bool requireDigit = true}) {
    final stop = _idStopRe.firstMatch(text);
    final scope = stop == null ? text : text.substring(0, stop.start);
    final compact = scope.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
    if (compact.length < 8 || compact.length > 64) return null;
    if (requireDigit && !RegExp(r'\d').hasMatch(compact)) return null;
    return compact;
  }

  // ── Descrição ───────────────────────────────────────────────────────

  String _buildDescription({
    required String type,
    required String? counterparty,
    required String foldedText,
  }) {
    final hasPix = _containsPhrase(foldedText, 'pix');
    final hasTransfer = _containsPhrase(foldedText, 'transferencia');
    final hasPayment =
        _containsPhrase(foldedText, 'pagamento') ||
        _containsPhrase(foldedText, 'boleto');

    String description;
    if (hasPix) {
      if (counterparty != null) {
        description = type == 'income'
            ? 'Pix de $counterparty'
            : 'Pix para $counterparty';
      } else {
        description = type == 'income' ? 'Pix recebido' : 'Pix enviado';
      }
    } else if (hasTransfer) {
      if (counterparty != null) {
        description = type == 'income'
            ? 'Transferência de $counterparty'
            : 'Transferência para $counterparty';
      } else {
        description = 'Comprovante';
      }
    } else if (hasPayment && type == 'expense' && counterparty != null) {
      description = 'Pagamento para $counterparty';
    } else {
      description = 'Comprovante';
    }

    return _truncate(description, 255);
  }

  // ── Utilidades de texto e geometria ─────────────────────────────────

  String _remainder(String original, int start) {
    if (start >= original.length) return '';
    final rest = original.substring(start);
    return rest.replaceFirst(RegExp(r'^\s*[\-–—:]?\s*'), '').trim();
  }

  int? _findLabelIndex(String folded, String label) {
    var from = 0;
    while (from <= folded.length - label.length) {
      final index = folded.indexOf(label, from);
      if (index < 0) return null;
      if (_hasLabelBoundaries(folded, index, label.length)) {
        return index + label.length;
      }
      from = index + 1;
    }
    return null;
  }

  bool _startsWithAnyLabel(String folded, List<String> labels) {
    for (final label in labels) {
      final end = _findLabelIndex(folded, label);
      if (end == null) continue;
      final prefix = folded.substring(0, end - label.length);
      if (prefix.trim().isEmpty) return true;
    }
    return false;
  }

  _LabelHit? _lastLabelIn(String folded, List<String> labels) {
    _LabelHit? best;
    for (final label in labels) {
      var from = folded.length - label.length;
      while (from >= 0) {
        final index = folded.lastIndexOf(label, from);
        if (index < 0) break;
        if (_hasLabelBoundaries(folded, index, label.length)) {
          if (best == null || index > best.index) {
            best = _LabelHit(label, index);
          }
          break;
        }
        from = index - 1;
      }
    }
    return best;
  }

  _LabelHit? _lastLabelBefore(String folded, int end, List<String> labels) {
    if (end <= 0) return null;
    final safeEnd = end > folded.length ? folded.length : end;
    return _lastLabelIn(folded.substring(0, safeEnd), labels);
  }

  bool _hasLabelBoundaries(String folded, int index, int length) {
    final beforeOk = index == 0 || !_isAsciiAlnum(folded[index - 1]);
    final afterIndex = index + length;
    final afterOk =
        afterIndex >= folded.length || !_isAsciiAlnum(folded[afterIndex]);
    return beforeOk && afterOk;
  }

  bool _hasNumericDate(String value) {
    for (final match in _numericDateRe.allMatches(value)) {
      if (match.start > 0 && _isOcrNumericChar(value[match.start - 1])) {
        continue;
      }
      if (match.end < value.length && _isOcrNumericChar(value[match.end])) {
        continue;
      }
      return true;
    }
    return false;
  }

  bool _containsPhrase(String foldedText, String phrase) {
    if (foldedText.isEmpty) return false;
    return ' $foldedText '.contains(' $phrase ');
  }

  bool _containsAnyLabel(String foldedText, List<String> labels) {
    return _lastLabelIn(foldedText, labels) != null;
  }

  String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) return value;
    return value.substring(0, maxLength).trimRight();
  }

  static bool _isAsciiAlnum(String character) {
    if (character.isEmpty) return false;
    final code = character.codeUnitAt(0);
    return (code >= 48 && code <= 57) ||
        (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122);
  }

  static bool _isOcrNumericChar(String character) {
    return character.isNotEmpty && _ocrDigits.contains(character);
  }

  static String _fixNumeric(String value) {
    return value
        .replaceAll('O', '0')
        .replaceAll('o', '0')
        .replaceAll('I', '1')
        .replaceAll('l', '1')
        .replaceAll('S', '5')
        .replaceAll('s', '5')
        .replaceAll('B', '8')
        .replaceAll('b', '8');
  }

  static String _fold(String value) {
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final character = String.fromCharCode(rune);
      final mapped = _accents[character] ?? character;
      if (mapped.length == 1 && _isAsciiAlnum(mapped)) {
        buffer.write(mapped);
      } else {
        buffer.write(' ');
      }
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Normaliza acentos e caixa preservando o comprimento, para que índices de
  /// rótulos possam ser usados no texto original.
  static String _foldKeepLength(String value) {
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final character = String.fromCharCode(rune);
      buffer.write(_accents[character] ?? character);
    }
    return buffer.toString();
  }

  static DateTime _dateOnly(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }

  static String _normalizeMatchingText(String value) {
    final replaced = value.replaceAll(_currencyRe, r'R$');
    return replaced.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int _daysInMonth(int year, int month) {
    const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && _isLeapYear(year)) return 29;
    return days[month - 1];
  }

  static bool _isLeapYear(int year) {
    return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
  }

  static int? _monthFromName(String name) {
    final key = _fold(name).replaceAll(' ', '');
    return _monthNames[key];
  }

  static const _ocrDigits = '0123456789OoIlSB';

  static const _accents = <String, String>{
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  static const _monthNames = <String, int>{
    'janeiro': 1,
    'jan': 1,
    'fevereiro': 2,
    'fev': 2,
    'marco': 3,
    'mar': 3,
    'abril': 4,
    'abr': 4,
    'maio': 5,
    'mai': 5,
    'junho': 6,
    'jun': 6,
    'julho': 7,
    'jul': 7,
    'agosto': 8,
    'ago': 8,
    'setembro': 9,
    'set': 9,
    'outubro': 10,
    'out': 10,
    'novembro': 11,
    'nov': 11,
    'dezembro': 12,
    'dez': 12,
  };

  static const _valueLabels = <String>[
    'valor da transferencia',
    'valor do pagamento',
    'valor pago',
    'valor total',
    'total pago',
    'valor',
  ];

  static const _ignoredAmountLabels = <String>[
    'saldo',
    'tarifa',
    'juros',
    'multa',
    'desconto',
    'limite',
  ];

  static const _amountLabels = <String>[
    ..._valueLabels,
    ..._ignoredAmountLabels,
  ];

  static const _positiveDateLabels = <String>[
    'data do pagamento',
    'data da transferencia',
    'data e hora',
    'realizado em',
    'efetuado em',
    'data',
  ];

  static const _ignoredDateLabels = <String>[
    'vencimento',
    'agendado para',
    'nascimento',
  ];

  static const _dateLabels = <String>[
    ..._positiveDateLabels,
    ..._ignoredDateLabels,
  ];

  static const _expensePhrases = <String>[
    'pix enviado',
    'transferencia enviada',
    'transferencia realizada',
    'pagamento efetuado',
    'pagamento realizado',
    'comprovante de pagamento',
    'voce pagou',
    'voce transferiu',
    'debito',
  ];

  static const _incomePhrases = <String>[
    'pix recebido',
    'transferencia recebida',
    'voce recebeu',
    'recebimento',
    'credito em conta',
    'devolucao recebida',
  ];

  static const _expenseCounterpartyLabels = <String>[
    'dados do recebedor',
    'quem recebeu',
    'favorecido',
    'recebedor',
    'destino',
    'para',
  ];

  static const _incomeCounterpartyLabels = <String>[
    'dados do pagador',
    'quem pagou',
    'pagador',
    'origem',
    'de',
  ];

  static const _counterpartyStopLabels = <String>[
    'valor da transferencia',
    'valor do pagamento',
    'valor total',
    'valor pago',
    'total pago',
    'valor',
    'data do pagamento',
    'data da transferencia',
    'data e hora',
    'data',
    'instituicao',
    'agencia',
    'conta',
    'chave',
    'cpf',
    'cnpj',
    'autenticacao',
    'codigo de autenticacao',
    'id da transacao',
    'nsu',
    'protocolo',
    'forma de pagamento',
    'tipo',
    'descricao',
    'saldo',
    'tarifa',
    'juros',
    'multa',
    'desconto',
    'limite',
    'destino',
    'favorecido',
    'recebedor',
    'quem recebeu',
    'dados do recebedor',
    'origem',
    'pagador',
    'quem pagou',
    'dados do pagador',
  ];

  static const _nameNoiseLabels = <String>[
    'agencia',
    'conta',
    'chave',
    'instituicao',
    'banco',
    'valor',
    'data',
    'autenticacao',
    'codigo de autenticacao',
    'id da transacao',
    'nsu',
    'protocolo',
    'forma de pagamento',
    'tipo',
    'descricao',
    'saldo',
    'tarifa',
    'juros',
    'multa',
    'desconto',
    'limite',
    'comprovante',
    'pix',
  ];

  static const _authenticationLabels = <String>[
    'codigo de autenticacao',
    'id da transacao',
    'autenticacao',
    'protocolo',
    'nsu',
  ];

  static const _institutionNames = <String, String>{
    'nubank': 'Nubank',
    'banco do brasil': 'Banco do Brasil',
    'itau': 'Itaú',
    'bradesco': 'Bradesco',
    'santander': 'Santander',
    'caixa': 'Caixa',
    'inter': 'Inter',
    'c6 bank': 'C6 Bank',
    'picpay': 'PicPay',
    'mercado pago': 'Mercado Pago',
    'pagbank': 'PagBank',
    'sicredi': 'Sicredi',
    'sicoob': 'Sicoob',
    'btg': 'BTG',
    'neon': 'Neon',
    'next': 'Next',
    'original': 'Original',
    'safra': 'Safra',
    'banrisul': 'Banrisul',
  };

  static final _currencyRe = RegExp(
    r'\bR\s*[\$S5](?=\s|$|[0-9OoIlSB])',
    caseSensitive: false,
  );

  static final _amountTokenRe = RegExp(
    r'((?:[0-9OoIlSB]{1,3}(?:\s*\.\s*[0-9OoIlSB]{3})+(?:\s*,\s*[0-9OoIlSB]{2})'
    r'|[0-9OoIlSB]+\s*,\s*[0-9OoIlSB]{2}))(?![0-9OoIlSB])',
  );

  static final _numericDateRe = RegExp(
    r'([0-9OoIlSB]{1,2})\s*([/\-.])\s*([0-9OoIlSB]{1,2})'
    r'\s*([/\-.])\s*([0-9OoIlSB]{2,4})',
  );

  static final _namedDateRe = RegExp(
    r'([0-9OoIlSB]{1,2})\s*(?:de\s+)?([A-Za-zÀ-ÿ]{3,})\.?\s*'
    r'(?:de\s+)?([0-9OoIlSB]{4})\b',
    caseSensitive: false,
  );

  static final _timeRe = RegExp(
    r'([0-9OoIlSB]{1,2})\s*[:hH]\s*([0-9OoIlSB]{2})'
    r'(?:\s*[:hH]\s*([0-9OoIlSB]{2}))?',
  );

  static final _documentNumberRe = RegExp(
    r'[\d*]{2,3}\s*\.?\s*[\d*]{3}\s*\.?\s*[\d*]{3}\s*[-/]?\s*[\d*]{2,4}',
  );

  static final _pixIdRe = RegExp(
    r'(?:^|[^0-9A-Za-z])([ED])'
    r'((?:[^0-9A-Za-z]*[0-9OoIlSB]){8})'
    r'((?:[^0-9A-Za-z]*[0-9OoIlSB]){12})'
    r'((?:[^0-9A-Za-z]*[0-9A-Za-z]){11})',
    caseSensitive: false,
  );

  static final _idStopRe = RegExp(
    r'\b(valor|data|saldo|tarifa|cpf|cnpj|agencia|conta|chave|pix|'
    r'forma de pagamento)\b',
    caseSensitive: false,
  );
}

/// Linha já normalizada para casamento de padrões.
class _ReceiptLine {
  _ReceiptLine({
    required this.original,
    required this.normalized,
    required this.folded,
    required this.foldedKeepLength,
    required this.height,
  });

  factory _ReceiptLine.from(RecognizedLine line) {
    final normalized = ReceiptExtractor._normalizeMatchingText(line.text);
    return _ReceiptLine(
      original: line.text,
      normalized: normalized,
      folded: ReceiptExtractor._fold(normalized),
      foldedKeepLength: ReceiptExtractor._foldKeepLength(normalized),
      height: line.height,
    );
  }

  final String original;
  final String normalized;
  final String folded;
  final String foldedKeepLength;
  final double height;
}

class _AmountCandidate {
  const _AmountCandidate({
    required this.cents,
    required this.height,
    required this.hasValueLabel,
    required this.ignored,
  });

  final int cents;
  final double height;
  final bool hasValueLabel;
  final bool ignored;
}

class _AmountResult {
  const _AmountResult(this.cents, {required this.lowConfidence});

  final int? cents;
  final bool lowConfidence;
}

class _DateCandidate {
  const _DateCandidate({
    required this.lineIndex,
    required this.date,
    required this.hasLabel,
  });

  final int lineIndex;
  final DateTime? date;
  final bool hasLabel;
}

class _DateResult {
  const _DateResult(this.date, {required this.lowConfidence});

  final DateTime? date;
  final bool lowConfidence;
}

class _RawDateMatch {
  const _RawDateMatch(this.start, this.date);

  final int start;
  final DateTime? date;
}

class _Time {
  const _Time(this.hour, this.minute, this.second);

  final int hour;
  final int minute;
  final int second;
}

class _TypeResult {
  const _TypeResult(this.type, {required this.lowConfidence});

  final String type;
  final bool lowConfidence;
}

class _LabelHit {
  const _LabelHit(this.label, this.index);

  final String label;
  final int index;
}

class _LabelContext {
  const _LabelContext(this.hit);

  final _LabelHit hit;
}

class _BlockStart {
  const _BlockStart(this.labelEnd);

  final int labelEnd;
}

class _BlockEntry {
  const _BlockEntry({required this.explicitName, required this.text});

  final bool explicitName;
  final String text;
}
