import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/bank_import/data/repositories/bank_import_lookup_repository.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/csv_statement_parser.dart';
import 'package:bestfin/features/bank_import/domain/parsers/ofx_parser.dart';
import 'package:bestfin/features/bank_import/domain/parsers/statement_text.dart';
import 'package:bestfin/features/bank_import/domain/usecases/commit_bank_import.dart';
import 'package:bestfin/features/bank_import/domain/usecases/resolve_bank_import_duplicates.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/categorization_rules/presentation/providers/categorization_rules_provider.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/category_token_model.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:bestfin/features/transactions/presentation/providers/quick_suggestions_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

final resolveBankImportDuplicatesProvider =
    Provider<ResolveBankImportDuplicates>((ref) {
      final database = ref.watch(databaseProvider);
      return ResolveBankImportDuplicates(
        DbBankImportLookup(database.transactionsDao),
      );
    });

final commitBankImportProvider = Provider<CommitBankImport>((ref) {
  return CommitBankImport(ref.watch(createTransactionsBulkProvider));
});

/// Estado do fluxo de importação de extrato (OFX/CSV).
class BankImportState {
  const BankImportState({
    this.fileName,
    this.format,
    this.csvTable,
    this.csvMapping,
    this.parsed,
    this.error,
    this.destination,
    this.rows = const [],
  });

  final String? fileName;
  final BankStatementFormat? format;

  /// Tabela crua do CSV — mantida para reprocessar quando o usuário ajusta o
  /// mapeamento de colunas.
  final CsvTable? csvTable;
  final CsvColumnMapping? csvMapping;
  final BankStatementParseResult? parsed;

  /// Erro do arquivo ou do mapeamento, pronto para a UI.
  final String? error;
  final BankImportDestination? destination;

  /// Linhas da revisão (preenchidas por `prepareReview`).
  final List<BankImportRow> rows;

  bool get hasFile => fileName != null;
  int get entryCount => parsed?.entries.length ?? 0;
  int get selectedCount => rows.where((row) => row.selected).length;

  BankImportState copyWith({
    CsvColumnMapping? csvMapping,
    BankStatementParseResult? parsed,
    bool clearParsed = false,
    String? error,
    bool clearError = false,
    BankImportDestination? destination,
    List<BankImportRow>? rows,
  }) {
    return BankImportState(
      fileName: fileName,
      format: format,
      csvTable: csvTable,
      csvMapping: csvMapping ?? this.csvMapping,
      parsed: clearParsed ? null : (parsed ?? this.parsed),
      error: clearError ? null : (error ?? this.error),
      destination: destination ?? this.destination,
      rows: rows ?? this.rows,
    );
  }
}

class BankImportNotifier extends Notifier<BankImportState> {
  static const _ofxParser = OfxParser();
  static const _csvParser = CsvStatementParser();

  @override
  BankImportState build() => const BankImportState();

  void reset() => state = const BankImportState();

  /// Lê o arquivo escolhido. O formato é decidido pelo conteúdo (um `.txt`
  /// ou `.csv` com OFX dentro é tratado como OFX). Nada é gravado aqui.
  void loadFile(String fileName, Uint8List bytes) {
    final destination = state.destination;
    try {
      final content = decodeStatementBytes(bytes);
      if (OfxParser.looksLikeOfx(content)) {
        final parsed = _ofxParser.parse(content);
        state = BankImportState(
          fileName: fileName,
          format: BankStatementFormat.ofx,
          parsed: parsed,
          destination: destination,
          error: parsed.entries.isEmpty
              ? 'Nenhum lançamento válido encontrado no arquivo.'
              : null,
        );
        return;
      }
      final table = _csvParser.readTable(content);
      final mapping = _csvParser.detectMapping(table);
      state = _withCsv(fileName, table, mapping, destination);
    } on BankImportException catch (e) {
      state = BankImportState(
        fileName: fileName,
        destination: destination,
        error: e.message,
      );
    } catch (_) {
      state = BankImportState(
        fileName: fileName,
        destination: destination,
        error: 'Não foi possível ler o arquivo.',
      );
    }
  }

  BankImportState _withCsv(
    String? fileName,
    CsvTable table,
    CsvColumnMapping mapping,
    BankImportDestination? destination,
  ) {
    BankStatementParseResult? parsed;
    String? error;
    try {
      parsed = _csvParser.parse(table, mapping);
      if (parsed.entries.isEmpty) {
        error =
            'Nenhuma linha válida com este mapeamento. Ajuste as colunas, o '
            'formato de data ou o separador decimal.';
      }
    } on BankImportException catch (e) {
      error = e.message;
    }
    return BankImportState(
      fileName: fileName,
      format: BankStatementFormat.csv,
      csvTable: table,
      csvMapping: mapping,
      parsed: parsed,
      destination: destination,
      error: error,
    );
  }

  /// Reprocessa o CSV com o mapeamento ajustado pelo usuário.
  void updateCsvMapping(CsvColumnMapping mapping) {
    final table = state.csvTable;
    if (table == null) return;
    state = _withCsv(state.fileName, table, mapping, state.destination);
  }

  void setDestination(BankImportDestination? destination) {
    state = BankImportState(
      fileName: state.fileName,
      format: state.format,
      csvTable: state.csvTable,
      csvMapping: state.csvMapping,
      parsed: state.parsed,
      error: state.error,
      destination: destination,
    );
  }

  /// Monta as linhas da revisão: deduplicação contra o banco e categoria
  /// sugerida (regras do usuário primeiro, depois o preditor existente).
  /// Retorna `false` quando não há o que revisar.
  Future<bool> prepareReview() async {
    final parsed = state.parsed;
    final destination = state.destination;
    if (parsed == null || destination == null || parsed.entries.isEmpty) {
      return false;
    }
    final resolved = await ref.read(resolveBankImportDuplicatesProvider)(
      parsed.entries,
      destination,
    );
    final rows = await _suggestCategories(resolved);
    if (!ref.mounted) return false;
    state = state.copyWith(rows: rows);
    return true;
  }

  Future<List<BankImportRow>> _suggestCategories(
    List<BankImportRow> rows,
  ) async {
    final database = ref.read(databaseProvider);
    final List<CategorizationRule> rules;
    try {
      rules = await ref.read(categorizationRuleRepositoryProvider).getRules();
    } catch (_) {
      return rows;
    }
    final categories = await database.categoriesDao.watchAllCategories().first;
    final allowedByType = <String, Set<String>>{
      for (final type in const ['income', 'expense'])
        type: {
          for (final c in categories)
            if (c.type == type &&
                !c.isArchived &&
                c.id != 'cat_opening_balance')
              c.id,
        },
    };
    final entityIds = {
      for (final e in await database.entitiesDao.getAllEntities()) e.id,
    };

    // Histórico e modelo de palavras por tipo — a predição é opcional: se
    // falhar, a linha só fica sem sugestão.
    final history = <TransactionType, List<TransactionModel>>{};
    final models = <TransactionType, CategoryTokenModel>{};
    for (final type in const [
      TransactionType.income,
      TransactionType.expense,
    ]) {
      if (!rows.any((row) => row.entry.type == type.name)) continue;
      try {
        history[type] = await ref.read(
          categoryPredictionHistoryProvider(type).future,
        );
        models[type] = await ref.read(categoryTokenModelProvider(type).future);
      } catch (_) {
        // Sem histórico/modelo: segue só com as regras.
      }
    }

    final now = DateTime.now();
    return [
      for (final row in rows)
        _suggestFor(
          row,
          rules: rules,
          allowed: allowedByType[row.entry.type] ?? const {},
          entityIds: entityIds,
          history: history,
          models: models,
          now: now,
        ),
    ];
  }

  BankImportRow _suggestFor(
    BankImportRow row, {
    required List<CategorizationRule> rules,
    required Set<String> allowed,
    required Set<String> entityIds,
    required Map<TransactionType, List<TransactionModel>> history,
    required Map<TransactionType, CategoryTokenModel> models,
    required DateTime now,
  }) {
    final entry = row.entry;
    final match = applyRules(
      rules,
      description: entry.description,
      type: entry.type,
      allowedCategoryIds: allowed,
    );
    if (match != null) {
      final entityId = match.entityId;
      return row.copyWith(
        categoryId: match.categoryId,
        entityId: entityId != null && entityIds.contains(entityId)
            ? entityId
            : null,
        categorySource: ImportCategorySource.rule,
      );
    }

    final type = TransactionType.fromString(entry.type);
    final typeHistory = history[type];
    if (typeHistory == null || typeHistory.isEmpty) return row;
    final prediction = predictCategoryWithSource(
      typeHistory,
      type: type,
      description: entry.description,
      now: now,
      allowedCategoryIds: allowed,
      tokenModel: models[type],
    );
    // O fallback "categoria mais frequente" marcaria o extrato inteiro com a
    // mesma categoria — só vale sugestão baseada na descrição.
    if (prediction == null ||
        (prediction.source != PredictionSource.description &&
            prediction.source != PredictionSource.tokens)) {
      return row;
    }
    return row.copyWith(
      categoryId: prediction.categoryId,
      categorySource: ImportCategorySource.prediction,
    );
  }

  void toggleRow(int index) {
    final rows = [...state.rows];
    if (index < 0 || index >= rows.length) return;
    rows[index] = rows[index].copyWith(selected: !rows[index].selected);
    state = state.copyWith(rows: rows);
  }

  /// Marca tudo (exceto duplicatas e créditos de cartão, que exigem decisão
  /// explícita) ou desmarca tudo.
  void setAllSelected(bool selected) {
    state = state.copyWith(
      rows: [
        for (final row in state.rows)
          row.copyWith(
            selected: selected && !row.isDuplicate && !row.needsAttention,
          ),
      ],
    );
  }

  void setCategory(int index, String? categoryId) {
    final rows = [...state.rows];
    if (index < 0 || index >= rows.length) return;
    rows[index] = categoryId == null
        ? rows[index].copyWith(clearCategory: true)
        : rows[index].copyWith(
            categoryId: categoryId,
            categorySource: ImportCategorySource.manual,
          );
    state = state.copyWith(rows: rows);
  }

  /// Substitui descrição, data e valor da linha [index] por [edited]. Retorna
  /// a mensagem de erro quando a edição é inválida (nada muda), ou `null`.
  String? updateEntry(int index, BankStatementEntry edited) {
    final rows = [...state.rows];
    if (index < 0 || index >= rows.length) return null;
    final entry = edited.copyWith(description: edited.description.trim());
    final problem = validateEditedStatementEntry(entry, DateTime.now());
    if (problem != null) return problem;
    rows[index] = rows[index].copyWith(entry: entry);
    state = state.copyWith(rows: rows);
    return null;
  }

  /// Grava as linhas selecionadas (tudo-ou-nada). Retorna quantas entraram.
  Future<int> commit() async {
    final destination = state.destination;
    final format = state.format;
    if (destination == null || format == null) return 0;
    return ref.read(commitBankImportProvider)(
      rows: state.rows,
      destination: destination,
      format: format,
    );
  }
}

final bankImportProvider =
    NotifierProvider<BankImportNotifier, BankImportState>(
      BankImportNotifier.new,
    );
