import 'package:bestfin/cli/tui/term.dart';
import 'package:bestfin/features/transactions/domain/models/bulk_transaction_item.dart';

/// Parser das linhas do "Lançar em lote" da TUI (task 58).
///
/// Formato por linha: `descrição; valor [; data] [; categoria]`, com o
/// **tipo**, a **conta** e a **data** compartilhados pelo lote (igual à tela
/// da GUI: tipo/data/conta são do lote, descrição/valor/categoria são por
/// linha). A data da linha, quando presente, sobrescreve a do lote.
/// Para `transfer`, a linha não aceita categoria e o destino vem de
/// [toAccountId]; descrição vazia vira `Transferência`, como na GUI.
///
/// Função pura: devolve os itens válidos (prontos para
/// [TransactionRepository.createTransactionsBulk]) e, para cada linha
/// inválida, o motivo.
class BulkParseResult {
  const BulkParseResult({required this.items, required this.problems});

  final List<BulkTransactionItem> items;

  /// `"<linha>" — motivo` para cada linha descartada.
  final List<String> problems;

  int get totalCents => items.fold<int>(0, (s, i) => s + i.amount);
}

const bulkTransferFallbackDescription = 'Transferência';

BulkParseResult parseBulkLines(
  List<String> lines, {
  required String accountId,
  String? categoryId,
  String type = 'expense',
  String? toAccountId,
  Map<String, String> categoryIdsByName = const {},
  DateTime? date,
  DateTime? now,
}) {
  final reference = date ?? now ?? DateTime.now();
  final items = <BulkTransactionItem>[];
  final problems = <String>[];
  final isTransfer = type == 'transfer';

  if (isTransfer && toAccountId == null) {
    return BulkParseResult(
      items: const [],
      problems: const ['transferência exige uma conta de destino'],
    );
  }

  for (final line in lines) {
    final parts = line.split(';').map((s) => s.trim()).toList();
    final reason = _validate(parts, type: type, categoryIdsByName: categoryIdsByName);
    if (reason != null) {
      problems.add('"$line" — $reason');
      continue;
    }
    final amount = Term.parseMoney(parts[1])!;
    final date = parts.length > 2 && parts[2].isNotEmpty
        ? (Term.parseDate(parts[2].trim()) ?? reference)
        : reference;
    // Categoria por linha (4º campo) vence a categoria comum do lote.
    final lineCategoryName = parts.length > 3 ? parts[3] : '';
    final lineCategoryId = lineCategoryName.isEmpty
        ? null
        : categoryIdsByName[lineCategoryName.toLowerCase()];
    items.add(
      BulkTransactionItem(
        date: date,
        description: parts[0].isEmpty ? bulkTransferFallbackDescription : parts[0],
        type: type,
        amount: amount,
        categoryId: isTransfer ? null : (lineCategoryId ?? categoryId),
        accountId: accountId,
        toAccountId: isTransfer ? toAccountId : null,
      ),
    );
  }

  return BulkParseResult(items: items, problems: problems);
}

String? _validate(
  List<String> parts, {
  required String type,
  required Map<String, String> categoryIdsByName,
}) {
  final isTransfer = type == 'transfer';
  if (parts.isEmpty) return 'linha vazia';
  final description = parts[0].trim();
  if (description.isEmpty && !isTransfer) return 'descrição vazia';
  if (parts.length < 2 || parts[1].trim().isEmpty) return 'falta o valor';
  final cents = Term.parseMoney(parts[1]);
  if (cents == null || cents <= 0) {
    return 'valor inválido: "${parts[1]}"';
  }
  if (parts.length > 2 && parts[2].trim().isNotEmpty) {
    if (Term.parseDate(parts[2].trim()) == null) {
      return 'data inválida: "${parts[2]}" (use dd/mm/aaaa)';
    }
  }
  if (parts.length > 3 && parts[3].trim().isNotEmpty) {
    if (isTransfer) return 'transferência não aceita categoria';
    if (!categoryIdsByName.containsKey(parts[3].trim().toLowerCase())) {
      return 'categoria desconhecida: "${parts[3]}"';
    }
  }
  return null;
}
