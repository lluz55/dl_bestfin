import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';

abstract class PdfBankParser {
  bool canHandle(String fullText);
  List<PdfParsedTransaction> parse(String fullText);

  // Handles "1.234,56" → 123456, "1234.56" → 123456 and "1.500" → 150000
  static int? parseAmountCents(String raw) {
    String normalized = raw.trim();
    if (normalized.contains(',') && normalized.contains('.')) {
      // pt-BR: ponto é separador de milhar e vírgula é decimal.
      normalized = normalized.replaceAll('.', '').replaceAll(',', '.');
    } else if (normalized.contains(',')) {
      normalized = normalized.replaceAll(',', '.');
    } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(normalized)) {
      // Sem vírgula e no formato de milhar pt-BR: "1.500", "1.234.567".
      normalized = normalized.replaceAll('.', '');
    }
    final value = double.tryParse(normalized);
    if (value == null) return null;
    return (value * 100).round();
  }
}
