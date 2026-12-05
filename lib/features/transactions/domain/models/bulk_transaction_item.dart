/// Uma linha de um lote de inserção em massa ("Inserir vários").
///
/// Mantém apenas os campos suportados pelo fluxo bulk — sem splits, metas,
/// cartão de crédito, sentimento ou notas. A auto-absorção de metas continua
/// acontecendo no repository a partir do [categoryId].
class BulkTransactionItem {
  final DateTime date;
  final String description;
  final String type; // 'income' | 'expense' | 'transfer'
  final int amount; // centavos
  final String? categoryId; // null para transferências
  final String? entityId; // null para transferências
  final String accountId;
  final String? toAccountId; // obrigatório para transferências
  final bool isCompleted;

  /// Quando não-nulo, todas as linhas do lote compartilham este id e são
  /// exibidas como um único lançamento agrupado. null = lançamentos avulsos.
  final String? groupId;

  /// Cartão de crédito de destino — quando informado, a linha vira despesa
  /// de cartão (sem entries; o valor fica em `rawAmount`). Usado pela
  /// importação de extratos; a tela "Inserir vários" não o preenche.
  final String? creditCardId;
  final String? notes;

  /// Identificador externo da importação (FITID/hash) — ver
  /// `Transactions.externalId`.
  final String? externalId;

  /// Origem do lançamento (`ofx`, `csv`...). null mantém o padrão do banco.
  final String? source;

  const BulkTransactionItem({
    required this.date,
    required this.description,
    required this.type,
    required this.amount,
    this.categoryId,
    this.entityId,
    required this.accountId,
    this.toAccountId,
    this.isCompleted = true,
    this.groupId,
    this.creditCardId,
    this.notes,
    this.externalId,
    this.source,
  });
}
