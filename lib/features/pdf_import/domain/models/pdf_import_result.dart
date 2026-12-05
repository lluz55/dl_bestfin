import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';

/// Resultado da importação de um PDF.
///
/// A lista de transações continua sendo o que a TUI consome (`call`); o aviso
/// de páginas escaneadas além do limite de OCR só é exposto por esta classe.
class PdfImportResult {
  const PdfImportResult({
    required this.transactions,
    this.ocrPageCount = 0,
    this.skippedOcrPageCount = 0,
    this.warningMessage,
  });

  /// Transações extraídas, na ordem em que aparecem no documento.
  final List<PdfParsedTransaction> transactions;

  /// Páginas efetivamente enviadas ao motor de OCR.
  final int ocrPageCount;

  /// Páginas-imagem que ficaram de fora por causa do limite de OCR.
  final int skippedOcrPageCount;

  /// Aviso pronto para a revisão. `null` quando nada foi omitido.
  final String? warningMessage;

  bool get hasWarning => warningMessage != null;
}
