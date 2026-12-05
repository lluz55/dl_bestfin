import 'dart:convert';

import 'package:bestfin/core/utils/text_fold.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:crypto/crypto.dart';

/// Gera o identificador externo de cada lançamento do extrato, na mesma
/// ordem de [entries]. É o que vai para `transactions.externalId` e permite
/// reconhecer a reimportação do mesmo arquivo (ou de extratos sobrepostos).
///
/// - Com `FITID` único no arquivo: `ofx:<destino>:<FITID>`.
/// - Sem `FITID` (CSV) ou com `FITID` repetido no arquivo (banco que não
///   gera ids confiáveis): `hash:<sha256>` de (destino, data, valor com
///   sinal, descrição normalizada).
/// - Lançamentos idênticos no mesmo arquivo (dois cafés iguais no mesmo dia)
///   recebem um contador de ocorrência no hash, para continuarem distintos e
///   ainda assim estáveis entre reimportações.
///
/// Função pura e determinística.
List<String> buildImportExternalIds(
  List<BankStatementEntry> entries, {
  required String destinationKey,
}) {
  final fitIdCount = <String, int>{};
  for (final entry in entries) {
    final fitId = entry.fitId;
    if (fitId != null) fitIdCount[fitId] = (fitIdCount[fitId] ?? 0) + 1;
  }

  final occurrences = <String, int>{};
  final ids = <String>[];
  for (final entry in entries) {
    final fitId = entry.fitId;
    if (fitId != null && fitIdCount[fitId] == 1) {
      ids.add('ofx:$destinationKey:$fitId');
      continue;
    }
    final base = importHashBase(entry, destinationKey: destinationKey);
    final occurrence = (occurrences[base] ?? 0) + 1;
    occurrences[base] = occurrence;
    final material = occurrence == 1 ? base : '$base|#$occurrence';
    ids.add('hash:${sha256.convert(utf8.encode(material))}');
  }
  return ids;
}

/// Texto canônico usado no hash de deduplicação de um lançamento.
String importHashBase(
  BankStatementEntry entry, {
  required String destinationKey,
}) {
  final date = entry.date;
  final day =
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  final signed = entry.type == 'expense'
      ? -entry.amountCents
      : entry.amountCents;
  return '$destinationKey|$day|$signed|${foldAndCollapse(entry.description)}';
}
