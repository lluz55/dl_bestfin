import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/usecases/build_import_external_ids.dart';

/// Transação já existente no app, vista pela deduplicação.
class ExistingTransactionRef {
  const ExistingTransactionRef({
    required this.id,
    required this.date,
    required this.amountCents,
    required this.type,
    this.externalId,
  });

  final String id;
  final DateTime date;
  final int amountCents;
  final String type;
  final String? externalId;
}

/// Porta de consulta usada por [ResolveBankImportDuplicates] — mantém o caso
/// de uso independente do Drift.
abstract class BankImportLookup {
  /// Transações cujo identificador externo está em [externalIds].
  Future<List<ExistingTransactionRef>> findByExternalIds(
    List<String> externalIds,
  );

  /// Transações do destino entre [start] (inclusive) e [end] (exclusive).
  Future<List<ExistingTransactionRef>> findInDateRange(
    BankImportDestination destination, {
    required DateTime start,
    required DateTime end,
  });
}

/// Janela (em dias) da detecção de provável duplicata.
const int kProbableDuplicateWindowDays = 2;

/// Monta as linhas da revisão marcando duplicatas:
///
/// 1. **Já importado** — o identificador externo (FITID/hash) já existe.
/// 2. **Provável duplicata** — existe transação no mesmo destino, do mesmo
///    tipo e valor, com data a até [kProbableDuplicateWindowDays] dias (ex.:
///    lançamento digitado à mão antes de importar o extrato). Cada transação
///    existente explica no máximo uma linha do arquivo.
///
/// Duplicatas entram **desmarcadas**; o usuário pode marcá-las na revisão.
/// Créditos em extrato de cartão também entram desmarcados
/// ([BankImportRow.needsAttention]).
class ResolveBankImportDuplicates {
  const ResolveBankImportDuplicates(this._lookup);

  final BankImportLookup _lookup;

  Future<List<BankImportRow>> call(
    List<BankStatementEntry> entries,
    BankImportDestination destination,
  ) async {
    if (entries.isEmpty) return const [];

    final externalIds = buildImportExternalIds(
      entries,
      destinationKey: destination.key,
    );
    final imported = <String, ExistingTransactionRef>{
      for (final ref in await _lookup.findByExternalIds(externalIds))
        if (ref.externalId != null) ref.externalId!: ref,
    };

    var minDate = entries.first.date;
    var maxDate = entries.first.date;
    for (final entry in entries) {
      if (entry.date.isBefore(minDate)) minDate = entry.date;
      if (entry.date.isAfter(maxDate)) maxDate = entry.date;
    }
    const window = Duration(days: kProbableDuplicateWindowDays);
    final candidates = await _lookup.findInDateRange(
      destination,
      start: _dayStart(minDate).subtract(window),
      end: _dayStart(maxDate).add(window).add(const Duration(days: 1)),
    );

    // Transações já associadas a uma linha (por id externo ou por
    // semelhança) não podem explicar outra linha.
    final consumed = <String>{for (final ref in imported.values) ref.id};
    final rows = <BankImportRow>[];

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final externalId = externalIds[i];
      final needsAttention = destination.isCreditCard && entry.type == 'income';

      final exact = imported[externalId];
      if (exact != null) {
        rows.add(
          BankImportRow(
            entry: entry,
            externalId: externalId,
            selected: false,
            duplicateStatus: ImportDuplicateStatus.alreadyImported,
            duplicateOfDate: exact.date,
            needsAttention: needsAttention,
          ),
        );
        continue;
      }

      ExistingTransactionRef? probable;
      var bestDistance = kProbableDuplicateWindowDays + 1;
      for (final candidate in candidates) {
        if (consumed.contains(candidate.id)) continue;
        if (candidate.amountCents != entry.amountCents) continue;
        if (candidate.type != entry.type) continue;
        final distance = _dayStart(
          candidate.date,
        ).difference(_dayStart(entry.date)).inDays.abs();
        if (distance < bestDistance) {
          bestDistance = distance;
          probable = candidate;
        }
      }

      if (probable != null) {
        consumed.add(probable.id);
        rows.add(
          BankImportRow(
            entry: entry,
            externalId: externalId,
            selected: false,
            duplicateStatus: ImportDuplicateStatus.probable,
            duplicateOfDate: probable.date,
            needsAttention: needsAttention,
          ),
        );
        continue;
      }

      rows.add(
        BankImportRow(
          entry: entry,
          externalId: externalId,
          selected: !needsAttention,
          needsAttention: needsAttention,
        ),
      );
    }
    return rows;
  }

  /// Meia-noite UTC do dia — diferença em dias imune a horário de verão.
  static DateTime _dayStart(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
}
