/// Formato do arquivo de extrato importado.
enum BankStatementFormat {
  ofx('ofx', 'OFX'),
  csv('csv', 'CSV');

  const BankStatementFormat(this.id, this.label);

  /// Gravado em `transactions.source`.
  final String id;
  final String label;
}

/// Tamanho máximo aceito para um arquivo de extrato (5 MB).
const int kBankImportMaxBytes = 5 * 1024 * 1024;

/// Máximo de lançamentos aceitos de um único arquivo.
const int kBankImportMaxEntries = 5000;

/// Valor máximo aceito por lançamento, em centavos (R$ 999.999.999,99).
const int kBankImportMaxAmountCents = 99999999999;

/// Tamanho máximo da descrição (limite da coluna `transactions.description`).
const int kBankImportMaxDescriptionLength = 255;

/// Quantos avisos de linha são guardados para exibição (a contagem total de
/// linhas ignoradas é sempre exata).
const int kBankImportMaxWarnings = 50;

/// Primeira data aceita em um extrato.
final DateTime kBankImportMinDate = DateTime(2000);

/// Última data aceita: um ano à frente de [now] (lançamentos futuros de
/// cartão existem, mas datas muito adiante indicam formato errado).
DateTime bankImportMaxDate(DateTime now) =>
    DateTime(now.year + 1, now.month, now.day, 23, 59, 59);

/// `true` quando [date] está dentro da faixa aceita.
bool isBankImportDateInRange(DateTime date, DateTime now) {
  return !date.isBefore(kBankImportMinDate) &&
      !date.isAfter(bankImportMaxDate(now));
}

/// Erro de validação do arquivo inteiro (tamanho, formato, vazio). A
/// mensagem já vem pronta para a UI, em pt-BR.
class BankImportException implements Exception {
  const BankImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Um lançamento lido do extrato, já validado.
class BankStatementEntry {
  const BankStatementEntry({
    required this.date,
    required this.description,
    required this.amountCents,
    required this.type,
    this.fitId,
  });

  /// Data do lançamento (sem fuso — o dia informado pelo banco).
  final DateTime date;
  final String description;

  /// Sempre positivo; o sentido está em [type].
  final int amountCents;

  /// `income` | `expense`
  final String type;

  /// Identificador do lançamento no banco (OFX `FITID`), quando existe.
  final String? fitId;
}

/// Resultado da leitura de um arquivo de extrato.
class BankStatementParseResult {
  const BankStatementParseResult({
    required this.format,
    required this.entries,
    this.warnings = const [],
    this.skippedCount = 0,
    this.isCreditCard = false,
  });

  final BankStatementFormat format;
  final List<BankStatementEntry> entries;

  /// Avisos legíveis sobre linhas ignoradas (até [kBankImportMaxWarnings]).
  final List<String> warnings;

  /// Total de linhas/lançamentos malformados que foram ignorados.
  final int skippedCount;

  /// Extrato de cartão de crédito (OFX `CCSTMTRS`).
  final bool isCreditCard;
}

/// Acumula lançamentos válidos e avisos de linhas ignoradas, aplicando as
/// validações comuns aos dois formatos (faixa de data/valor, descrição,
/// limite de quantidade).
class BankStatementCollector {
  BankStatementCollector({required this.now});

  final DateTime now;
  final List<BankStatementEntry> entries = [];
  final List<String> warnings = [];
  int skippedCount = 0;

  bool get isFull => entries.length >= kBankImportMaxEntries;

  void skip(String where, String reason) {
    skippedCount++;
    if (warnings.length < kBankImportMaxWarnings) {
      warnings.add('$where: $reason');
    }
  }

  /// Valida e adiciona um lançamento. [signedCents] negativo = despesa.
  /// Retorna `false` (com aviso registrado) quando o lançamento é rejeitado.
  bool add({
    required String where,
    required DateTime? date,
    required int? signedCents,
    required String description,
    String? fitId,
  }) {
    if (isFull) {
      skip(where, 'limite de $kBankImportMaxEntries lançamentos atingido');
      return false;
    }
    if (date == null) {
      skip(where, 'data inválida');
      return false;
    }
    if (!isBankImportDateInRange(date, now)) {
      skip(where, 'data fora da faixa aceita');
      return false;
    }
    if (signedCents == null) {
      skip(where, 'valor inválido');
      return false;
    }
    if (signedCents == 0) {
      skip(where, 'valor zerado');
      return false;
    }
    if (signedCents.abs() > kBankImportMaxAmountCents) {
      skip(where, 'valor fora da faixa aceita');
      return false;
    }
    var text = description.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Caracteres de controle não fazem parte de uma descrição válida.
    text = text.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    if (text.isEmpty) text = 'Sem descrição';
    if (text.length > kBankImportMaxDescriptionLength) {
      text = text.substring(0, kBankImportMaxDescriptionLength);
    }
    final id = fitId?.trim() ?? '';
    entries.add(
      BankStatementEntry(
        date: date,
        description: text,
        amountCents: signedCents.abs(),
        type: signedCents < 0 ? 'expense' : 'income',
        fitId: id.isEmpty || id.length > 255 ? null : id,
      ),
    );
    return true;
  }

  BankStatementParseResult build(
    BankStatementFormat format, {
    bool isCreditCard = false,
  }) {
    return BankStatementParseResult(
      format: format,
      entries: List.unmodifiable(entries),
      warnings: List.unmodifiable(warnings),
      skippedCount: skippedCount,
      isCreditCard: isCreditCard,
    );
  }
}
