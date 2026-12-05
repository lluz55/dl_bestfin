import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';

/// Situação de um lançamento do extrato frente ao que já existe no app.
enum ImportDuplicateStatus {
  /// Nada parecido encontrado.
  none,

  /// Já importado: mesmo identificador externo (FITID ou hash).
  alreadyImported,

  /// Provável duplicata: mesmo destino e valor, data a até 2 dias.
  probable,
}

/// De onde veio a categoria sugerida de uma linha.
enum ImportCategorySource { none, rule, prediction, manual }

/// Destino da importação: uma conta ou um cartão de crédito.
class BankImportDestination {
  const BankImportDestination({required this.accountId, this.creditCardId});

  /// Conta de destino — para cartão, a conta vinculada a ele.
  final String accountId;
  final String? creditCardId;

  bool get isCreditCard => creditCardId != null;

  /// Chave embutida no identificador externo (escopo da deduplicação).
  String get key => creditCardId != null ? 'card:$creditCardId' : accountId;
}

/// Linha da revisão de importação: o lançamento do extrato mais o estado de
/// seleção, categoria sugerida e marcação de duplicata.
class BankImportRow {
  const BankImportRow({
    required this.entry,
    required this.externalId,
    this.selected = true,
    this.categoryId,
    this.entityId,
    this.categorySource = ImportCategorySource.none,
    this.duplicateStatus = ImportDuplicateStatus.none,
    this.duplicateOfDate,
    this.needsAttention = false,
  });

  final BankStatementEntry entry;

  /// Identificador gravado em `transactions.externalId`. Calculado a partir
  /// da linha original do arquivo e mantido quando o usuário edita [entry] na
  /// revisão — a reimportação do mesmo arquivo continua sendo reconhecida.
  final String externalId;
  final bool selected;
  final String? categoryId;

  /// Favorecido definido por uma regra do usuário, quando houver.
  final String? entityId;
  final ImportCategorySource categorySource;
  final ImportDuplicateStatus duplicateStatus;

  /// Data da transação existente que originou a marcação de duplicata.
  final DateTime? duplicateOfDate;

  /// Crédito em extrato de cartão (pagamento de fatura/estorno): entra
  /// desmarcado para o usuário decidir.
  final bool needsAttention;

  bool get isDuplicate => duplicateStatus != ImportDuplicateStatus.none;

  BankImportRow copyWith({
    BankStatementEntry? entry,
    bool? selected,
    String? categoryId,
    String? entityId,
    ImportCategorySource? categorySource,
    bool clearCategory = false,
  }) {
    return BankImportRow(
      entry: entry ?? this.entry,
      externalId: externalId,
      selected: selected ?? this.selected,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      entityId: clearCategory ? null : (entityId ?? this.entityId),
      categorySource: clearCategory
          ? ImportCategorySource.none
          : (categorySource ?? this.categorySource),
      duplicateStatus: duplicateStatus,
      duplicateOfDate: duplicateOfDate,
      needsAttention: needsAttention,
    );
  }
}
