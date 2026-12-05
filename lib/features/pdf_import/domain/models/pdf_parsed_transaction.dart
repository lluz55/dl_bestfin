/// De onde veio o texto que originou a transação importada.
enum ImportOrigin {
  /// Texto nativo de um PDF (camada de texto).
  pdfText,

  /// Texto reconhecido por OCR (imagem ou página escaneada).
  ocr,
}

/// Campos do comprovante que merecem destaque na revisão.
enum ReceiptField { amount, date, type, counterparty }

class PdfParsedTransaction {
  final DateTime date;
  final String description;
  final int amountCents;
  final String type; // 'income' | 'expense'
  final String accountName;
  final String institution;

  /// Origem do texto. OCR é revisado com mais rigor na tela de revisão.
  final ImportOrigin origin;

  /// Favorecido (despesa) ou pagador (receita).
  final String? counterparty;

  /// Identificador do comprovante (Pix E2E, autenticação) usado na detecção
  /// de duplicatas.
  final String? receiptId;

  /// Campos que devem ser destacados na revisão por baixa confiança.
  final Set<ReceiptField> lowConfidence;

  /// Id da transação existente com o mesmo [receiptId], quando encontrada.
  final String? duplicateOf;

  /// Data da transação existente apontada por [duplicateOf], usada no aviso
  /// "Já importado em dd/MM/yyyy".
  final DateTime? duplicateOfDate;

  /// Id da transação existente com mesmo valor, tipo e data — possível
  /// duplicata de um item **sem** [receiptId]. Só gera aviso na revisão; o
  /// item continua selecionado e o usuário decide.
  final String? possibleDuplicateOf;

  bool selected;

  PdfParsedTransaction({
    required this.date,
    required this.description,
    required this.amountCents,
    required this.type,
    required this.accountName,
    required this.institution,
    this.selected = true,
    this.origin = ImportOrigin.pdfText,
    this.counterparty,
    this.receiptId,
    this.lowConfidence = const <ReceiptField>{},
    this.duplicateOf,
    this.duplicateOfDate,
    this.possibleDuplicateOf,
  });

  PdfParsedTransaction copyWith({
    DateTime? date,
    String? description,
    int? amountCents,
    String? type,
    String? accountName,
    String? institution,
    bool? selected,
    ImportOrigin? origin,
    String? counterparty,
    String? receiptId,
    Set<ReceiptField>? lowConfidence,
    String? duplicateOf,
    DateTime? duplicateOfDate,
    String? possibleDuplicateOf,
  }) {
    return PdfParsedTransaction(
      date: date ?? this.date,
      description: description ?? this.description,
      amountCents: amountCents ?? this.amountCents,
      type: type ?? this.type,
      accountName: accountName ?? this.accountName,
      institution: institution ?? this.institution,
      selected: selected ?? this.selected,
      origin: origin ?? this.origin,
      counterparty: counterparty ?? this.counterparty,
      receiptId: receiptId ?? this.receiptId,
      lowConfidence: lowConfidence ?? this.lowConfidence,
      duplicateOf: duplicateOf ?? this.duplicateOf,
      duplicateOfDate: duplicateOfDate ?? this.duplicateOfDate,
      possibleDuplicateOf: possibleDuplicateOf ?? this.possibleDuplicateOf,
    );
  }
}
