import 'dart:convert';
import 'dart:typed_data';

import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';

/// Decodifica os bytes de um extrato em texto.
///
/// Tenta UTF-8 estrito (com ou sem BOM); se os bytes não forem UTF-8 válido,
/// cai para Windows-1252 — superconjunto do Latin-1 (ISO-8859-1) que cobre os
/// extratos brasileiros nos dois encodings, incluindo €, aspas tipográficas e
/// travessões da faixa 0x80–0x9F.
///
/// Lança [BankImportException] para arquivo vazio, grande demais ou binário.
String decodeStatementBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const BankImportException('O arquivo está vazio.');
  }
  if (bytes.length > kBankImportMaxBytes) {
    throw const BankImportException(
      'O arquivo é grande demais (máximo de 5 MB).',
    );
  }
  // Byte nulo indica arquivo binário (ou UTF-16, não suportado).
  final probe = bytes.length > 4096 ? 4096 : bytes.length;
  for (var i = 0; i < probe; i++) {
    if (bytes[i] == 0) {
      throw const BankImportException(
        'O arquivo não parece ser um extrato em texto.',
      );
    }
  }

  var start = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    start = 3;
  }
  final content = start == 0 ? bytes : Uint8List.sublistView(bytes, start);
  try {
    return utf8.decode(content);
  } on FormatException {
    return decodeWindows1252(content);
  }
}

/// Converte um valor monetário textual em centavos (com sinal).
///
/// [decimalSeparator] (`,` ou `.`) define qual símbolo separa os centavos; o
/// outro é tratado como separador de milhar. `null` = detectar: o último
/// separador presente é o decimal (formato do OFX, que não usa milhar).
/// Aceita `R$`, espaços, sinal à esquerda ou à direita e parênteses para
/// negativos. Retorna `null` quando o texto não é um número.
int? parseStatementAmount(String raw, {String? decimalSeparator}) {
  var text = raw.trim();
  if (text.isEmpty || text.length > 32) return null;

  var negative = false;
  if (text.startsWith('(') && text.endsWith(')')) {
    negative = true;
    text = text.substring(1, text.length - 1);
  }
  text = text
      .replaceAll(RegExp(r'R\$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[\s ]'), '');
  if (text.endsWith('-')) {
    negative = !negative;
    text = text.substring(0, text.length - 1);
  } else if (text.endsWith('+')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.startsWith('-')) {
    negative = !negative;
    text = text.substring(1);
  } else if (text.startsWith('+')) {
    text = text.substring(1);
  }
  // Sufixos D/C de alguns extratos ("123,45 D").
  final suffix = RegExp(r'^(.*\d)([DdCc])$').firstMatch(text);
  if (suffix != null) {
    if (suffix.group(2)!.toLowerCase() == 'd') negative = !negative;
    text = suffix.group(1)!;
  }
  if (!RegExp(r'^[\d.,]+$').hasMatch(text)) return null;
  if (!RegExp(r'\d').hasMatch(text)) return null;

  var decimal = decimalSeparator;
  if (decimal == null) {
    final lastDot = text.lastIndexOf('.');
    final lastComma = text.lastIndexOf(',');
    if (lastDot < 0 && lastComma < 0) {
      decimal = '.';
    } else {
      decimal = lastDot > lastComma ? '.' : ',';
    }
  }
  final thousands = decimal == ',' ? '.' : ',';
  text = text.replaceAll(thousands, '');
  final parts = text.split(decimal);
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? '0' : parts[0];
  var fraction = parts.length == 2 ? parts[1] : '';
  if (whole.length > 12) return null;

  // Arredonda a partir da terceira casa decimal.
  var roundUp = false;
  if (fraction.length > 2) {
    roundUp = fraction.codeUnitAt(2) >= 0x35; // '5'
    fraction = fraction.substring(0, 2);
  }
  fraction = fraction.padRight(2, '0');
  final wholeValue = int.tryParse(whole);
  final fractionValue = int.tryParse(fraction);
  if (wholeValue == null || fractionValue == null) return null;
  final cents = wholeValue * 100 + fractionValue + (roundUp ? 1 : 0);
  return negative ? -cents : cents;
}

/// Monta um [DateTime] local validando dia/mês (rejeita 31/02 etc.).
DateTime? buildStatementDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}

/// Code points do Windows-1252 para os bytes 0x80–0x9F, onde ele difere do
/// Latin-1 (que ali tem caracteres de controle). `0` = byte não definido,
/// mantido como no Latin-1.
const List<int> _cp1252High = [
  0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0, //
  0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178, //
];

/// Decodifica Windows-1252: igual ao Latin-1, exceto na faixa 0x80–0x9F, em
/// que aparecem €, aspas tipográficas, travessões e afins — comuns em
/// descrições de extratos gerados no Windows.
String decodeWindows1252(List<int> bytes) {
  final codes = List<int>.generate(bytes.length, (i) {
    final b = bytes[i];
    if (b < 0x80 || b > 0x9F) return b;
    final mapped = _cp1252High[b - 0x80];
    return mapped == 0 ? b : mapped;
  });
  return String.fromCharCodes(codes);
}
