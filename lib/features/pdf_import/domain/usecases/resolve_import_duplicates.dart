import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';

/// Transação já existente encontrada ao resolver duplicatas.
class DuplicateMatch {
  const DuplicateMatch({required this.transactionId, required this.date});

  final String transactionId;

  /// Data da transação existente — usada pela revisão no aviso
  /// "Já importado em dd/MM/yyyy".
  final DateTime date;
}

/// Porta de consulta de duplicatas usada por [ResolveImportDuplicates].
///
/// Mantém o caso de uso independente do Drift: a implementação real fica em
/// `data/repositories/import_duplicate_repository.dart` e os testes podem
/// usar um fake em memória.
abstract class DuplicateLookup {
  /// Transação cujo `notes` contém `Comprovante: <receiptId>`.
  Future<DuplicateMatch?> findByReceiptId(String receiptId);

  /// Transação com o mesmo valor (centavos), tipo e dia — candidata a
  /// duplicata de um item sem identificador.
  Future<DuplicateMatch?> findPossibleDuplicate({
    required int amountCents,
    required String type,
    required DateTime date,
  });
}

/// Preenche as marcações de duplicata da revisão de importação.
///
/// Regras (task 82, §7):
/// - Item com `receiptId` já gravado no banco: recebe `duplicateOf` e é
///   desmarcado (`selected: false`).
/// - `receiptId` repetido na mesma importação: mantém só o primeiro; os
///   demais são descartados da lista retornada.
/// - Item sem `receiptId`: quando existe transação com mesmo valor, tipo e
///   data, recebe `possibleDuplicateOf` (aviso) e **continua** selecionado.
///
/// A marcação de possível duplicata é um campo do modelo
/// ([PdfParsedTransaction.possibleDuplicateOf]) em vez de um conjunto de
/// índices no resultado: sobrevive a remoções/reordenações da lista e a
/// revisão consegue exibir o aviso direto no item, como faz com `duplicateOf`.
class ResolveImportDuplicates {
  const ResolveImportDuplicates(this._lookup);

  final DuplicateLookup _lookup;

  Future<List<PdfParsedTransaction>> call(
    List<PdfParsedTransaction> transactions,
  ) async {
    final seenReceiptIds = <String>{};
    final resolved = <PdfParsedTransaction>[];

    for (final transaction in transactions) {
      final receiptId = transaction.receiptId?.trim() ?? '';

      if (receiptId.isNotEmpty) {
        if (!seenReceiptIds.add(receiptId)) {
          // Mesmo comprovante duas vezes na mesma importação: fica o primeiro.
          continue;
        }
        final match = await _lookup.findByReceiptId(receiptId);
        resolved.add(
          match == null
              ? transaction
              : transaction.copyWith(
                  selected: false,
                  duplicateOf: match.transactionId,
                  duplicateOfDate: match.date,
                ),
        );
        continue;
      }

      final match = await _lookup.findPossibleDuplicate(
        amountCents: transaction.amountCents,
        type: transaction.type,
        date: transaction.date,
      );
      resolved.add(
        match == null
            ? transaction
            : transaction.copyWith(possibleDuplicateOf: match.transactionId),
      );
    }

    return resolved;
  }
}
