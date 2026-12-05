import 'dart:typed_data';

import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/statement_text.dart';

/// Parser de extratos OFX escrito à mão — sem dependência externa.
///
/// Suporta OFX 1.x (SGML, onde as tags de valor não são fechadas) e 2.x
/// (XML), de conta corrente/poupança (`STMTRS`) e de cartão de crédito
/// (`CCSTMTRS`). De cada `STMTTRN` lê `DTPOSTED`, `TRNAMT`, `FITID`, `NAME`
/// e `MEMO`; `TRNTYPE` só é usado quando o valor vem sem sinal.
///
/// Lançamentos malformados são ignorados e reportados em
/// [BankStatementParseResult.warnings]; só problemas do arquivo inteiro
/// lançam [BankImportException].
class OfxParser {
  const OfxParser();

  static final RegExp _transactionBlock = RegExp(
    r'<STMTTRN>(.*?)(?=</STMTTRN>|<STMTTRN>|</BANKTRANLIST>|$)',
    caseSensitive: false,
    dotAll: true,
  );

  /// Tipos de `TRNTYPE` que representam saída de dinheiro.
  static const Set<String> _debitTypes = {
    'DEBIT',
    'PAYMENT',
    'CHECK',
    'FEE',
    'SRVCHG',
    'ATM',
    'POS',
    'CASH',
    'DIRECTDEBIT',
    'REPEATPMT',
  };

  /// `true` quando o conteúdo parece OFX.
  static bool looksLikeOfx(String text) {
    final head = text.length > 4096 ? text.substring(0, 4096) : text;
    final upper = head.toUpperCase();
    return upper.contains('<OFX') || upper.contains('OFXHEADER');
  }

  BankStatementParseResult parseBytes(Uint8List bytes, {DateTime? now}) {
    return parse(decodeStatementBytes(bytes), now: now);
  }

  BankStatementParseResult parse(String content, {DateTime? now}) {
    if (!looksLikeOfx(content)) {
      throw const BankImportException('O arquivo não é um extrato OFX válido.');
    }
    // CDATA do OFX 2.x: mantém só o conteúdo.
    final text = content.replaceAll('<![CDATA[', '').replaceAll(']]>', '');
    final upper = text.toUpperCase();
    final isCreditCard =
        upper.contains('<CCSTMTRS') || upper.contains('<CREDITCARDMSGSRSV1');

    final collector = BankStatementCollector(now: now ?? DateTime.now());
    var index = 0;
    for (final match in _transactionBlock.allMatches(text)) {
      index++;
      final block = match.group(1) ?? '';
      final where = 'Lançamento $index';

      final amountText = _tag(block, 'TRNAMT');
      var cents = amountText == null ? null : parseStatementAmount(amountText);
      // Alguns bancos emitem o valor sem sinal e indicam o sentido no tipo.
      if (cents != null && cents > 0 && amountText != null) {
        final hasSign = amountText.contains('-') || amountText.contains('+');
        final type = _tag(block, 'TRNTYPE')?.toUpperCase();
        if (!hasSign && type != null && _debitTypes.contains(type)) {
          cents = -cents;
        }
      }

      final name = _tag(block, 'NAME') ?? '';
      final memo = _tag(block, 'MEMO') ?? '';
      final description = name.isEmpty
          ? memo
          : (memo.isEmpty || memo.toLowerCase() == name.toLowerCase()
                ? name
                : '$name - $memo');

      collector.add(
        where: where,
        date: _parseDate(_tag(block, 'DTPOSTED')),
        signedCents: cents,
        description: description,
        fitId: _tag(block, 'FITID'),
      );
    }

    if (index == 0) {
      throw const BankImportException(
        'Nenhum lançamento encontrado no arquivo OFX.',
      );
    }
    return collector.build(BankStatementFormat.ofx, isCreditCard: isCreditCard);
  }

  /// Valor de `<TAG>` dentro de [block]: até a próxima tag ou fim de linha
  /// (SGML não fecha tags de valor). Entidades são decodificadas.
  static String? _tag(String block, String tag) {
    final match = RegExp(
      '<$tag>([^<\\r\\n]*)',
      caseSensitive: false,
    ).firstMatch(block);
    if (match == null) return null;
    final value = _decodeEntities(match.group(1) ?? '').trim();
    return value.isEmpty ? null : value;
  }

  static String _decodeEntities(String value) {
    if (!value.contains('&')) return value;
    return value
        .replaceAllMapped(RegExp(r'&#(\d{1,6});'), (m) {
          final code = int.tryParse(m.group(1)!);
          if (code == null || code < 0x20 || code > 0x10FFFF) return '';
          return String.fromCharCode(code);
        })
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&');
  }

  /// `YYYYMMDD[HHMMSS[.XXX]][[fuso]]` — só a data é usada (o dia informado
  /// pelo banco, sem conversão de fuso).
  static DateTime? _parseDate(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(raw.trim());
    if (match == null) return null;
    return buildStatementDate(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  }
}
