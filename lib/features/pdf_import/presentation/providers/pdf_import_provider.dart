import 'dart:async';
import 'dart:typed_data';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/pdf_import/data/repositories/import_duplicate_repository.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/import_pdf_usecase.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/resolve_import_duplicates.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/text_recognizer_provider.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transaction.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';

final importPdfUseCaseProvider = Provider<ImportPdfUseCase>((ref) {
  return ImportPdfUseCase(textRecognizer: ref.watch(textRecognizerProvider));
});

final _createTransactionProvider = Provider<CreateTransaction>((ref) {
  final db = ref.watch(databaseProvider);
  return CreateTransaction(TransactionRepositoryImpl(db));
});

/// Resolve duplicatas de uma importação de comprovantes contra o banco local.
/// A revisão chama `ref.read(resolveImportDuplicatesProvider)(transactions)`.
final resolveImportDuplicatesProvider = Provider<ResolveImportDuplicates>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return ResolveImportDuplicates(DbImportDuplicateLookup(db.transactionsDao));
});

/// Nota gravada em `notes` para identificar o comprovante que originou a
/// transação. É o que permite detectar reimportação do mesmo comprovante.
String? receiptNotes(String? receiptId) {
  final id = receiptId?.trim() ?? '';
  return id.isEmpty ? null : 'Comprovante: $id';
}

class PdfImportNotifier
    extends Notifier<AsyncValue<List<PdfParsedTransaction>>> {
  @override
  AsyncValue<List<PdfParsedTransaction>> build() => const AsyncValue.data([]);

  Future<void> parsePdf(Uint8List bytes) async {
    state = const AsyncValue.loading();
    final useCase = ref.read(importPdfUseCaseProvider);
    state = await AsyncValue.guard(() => useCase(bytes));
  }

  void toggleSelection(int index) {
    final list = state.value;
    if (list == null) return;
    final updated = List<PdfParsedTransaction>.from(list);
    final transaction = updated[index];
    // Valor ausente/zero não pode ser marcado até ser preenchido.
    if (!transaction.selected && transaction.amountCents <= 0) return;
    updated[index] = transaction.copyWith(selected: !transaction.selected);
    state = AsyncValue.data(updated);
  }

  void setAllSelected(bool selected) {
    final list = state.value;
    if (list == null) return;
    state = AsyncValue.data([
      for (final transaction in list)
        transaction.copyWith(
          selected:
              selected &&
              transaction.amountCents > 0 &&
              transaction.duplicateOf == null,
        ),
    ]);
  }

  void updateDescription(int index, String description) {
    final list = state.value;
    if (list == null) return;
    final updated = List<PdfParsedTransaction>.from(list);
    final transaction = updated[index];
    updated[index] = _withRuleCategory(
      transaction.copyWith(
        description: description,
        lowConfidence: _without(
          transaction.lowConfidence,
          ReceiptField.counterparty,
        ),
      ),
    );
    state = AsyncValue.data(updated);
  }

  void updateAmount(int index, int amountCents) {
    final list = state.value;
    if (list == null) return;
    final updated = List<PdfParsedTransaction>.from(list);
    final transaction = updated[index];
    final wasMissing = transaction.amountCents <= 0;
    updated[index] = transaction.copyWith(
      amountCents: amountCents,
      lowConfidence: _without(transaction.lowConfidence, ReceiptField.amount),
      selected: amountCents <= 0
          ? false
          : (wasMissing && transaction.duplicateOf == null
                ? true
                : transaction.selected),
    );
    state = AsyncValue.data(updated);
  }

  void updateDate(int index, DateTime date) {
    final list = state.value;
    if (list == null) return;
    final updated = List<PdfParsedTransaction>.from(list);
    final transaction = updated[index];
    updated[index] = transaction.copyWith(
      date: date,
      lowConfidence: _without(transaction.lowConfidence, ReceiptField.date),
    );
    state = AsyncValue.data(updated);
  }

  void updateType(int index, String type) {
    final list = state.value;
    if (list == null) return;
    final updated = List<PdfParsedTransaction>.from(list);
    final transaction = updated[index];
    updated[index] = _withRuleCategory(
      transaction.copyWith(
        type: type,
        lowConfidence: _without(transaction.lowConfidence, ReceiptField.type),
      ),
    );
    state = AsyncValue.data(updated);
  }

  void setTransactions(List<PdfParsedTransaction> transactions) {
    // Itens sem valor (ou já importados) sempre entram desmarcados.
    state = AsyncValue.data([
      for (final transaction in transactions)
        transaction.amountCents <= 0 || transaction.duplicateOf != null
            ? transaction.copyWith(selected: false)
            : transaction,
    ]);
    unawaited(_applyRuleCategories());
  }

  /// Regras do usuário e categorias, carregadas uma vez por revisão.
  _RuleContext? _rules;

  AppDatabase get _database => ref.read(databaseProvider);

  Future<_RuleContext> _loadRules() async {
    final cached = _rules;
    if (cached != null) return cached;
    // Lê direto do DAO: o repositório de regras arrasta o de transações, que
    // assina streams do drift só para isto.
    final rules = [
      for (final row in await _database.categorizationRulesDao.getAllRules())
        CategorizationRuleRepositoryImpl.fromRow(row),
    ];
    final categories = rules.isEmpty
        ? const <Category>[]
        : await _database.select(_database.categories).get();
    return _rules = _RuleContext(rules, categories);
  }

  /// Preenche [PdfParsedTransaction.ruleCategoryId] de cada item para que a
  /// revisão mostre a categoria que a regra vai aplicar (task 86).
  Future<void> _applyRuleCategories() async {
    final _RuleContext context;
    try {
      context = await _loadRules();
    } catch (_) {
      // Sem regras legíveis: os itens seguem sem categoria, como antes.
      return;
    }
    if (!ref.mounted || context.rules.isEmpty) return;
    final list = state.value;
    if (list == null) return;
    state = AsyncValue.data([for (final tx in list) _withRuleCategory(tx)]);
  }

  /// Recalcula a categoria de regra de [tx] com as regras já carregadas.
  /// Antes do carregamento, devolve [tx] sem mudanças.
  PdfParsedTransaction _withRuleCategory(PdfParsedTransaction tx) {
    final context = _rules;
    if (context == null || context.rules.isEmpty) return tx;
    final match = applyRules(
      context.rules,
      description: tx.description,
      entityName: tx.counterparty,
      type: tx.type,
      allowedCategoryIds: context.allowedFor(tx.type),
    );
    if (match == null) return tx.copyWith(clearRuleCategory: true);
    return tx.copyWith(
      ruleCategoryId: match.categoryId,
      ruleCategoryName: context.nameOf(match.categoryId),
    );
  }

  static Set<ReceiptField> _without(
    Set<ReceiptField> fields,
    ReceiptField field,
  ) {
    if (!fields.contains(field)) return fields;
    return {...fields}..remove(field);
  }

  void reset() {
    _rules = null;
    state = const AsyncValue.data([]);
  }

  /// Commits selected transactions to the database.
  /// Returns the count of imported transactions.
  Future<int> commitImport(String accountId) async {
    final list = state.value ?? [];
    final selected = list
        .where((t) => t.selected && t.amountCents > 0)
        .toList();
    if (selected.isEmpty) return 0;

    // Regras de categorização do usuário (task 86): a primeira que casa com a
    // descrição ou com o favorecido define a categoria do item importado — a
    // mesma mostrada na revisão. Sem regra, o item entra sem categoria.
    await _loadRules();

    final createTx = ref.read(_createTransactionProvider);
    for (final tx in selected) {
      final ruleCategoryId = _withRuleCategory(tx).ruleCategoryId;
      await createTx(
        date: tx.date,
        description: tx.description,
        type: tx.type,
        amount: tx.amountCents,
        accountId: accountId,
        categoryId: ruleCategoryId,
        notes: receiptNotes(tx.receiptId),
      );
    }
    return selected.length;
  }
}

/// Regras do usuário e as categorias usadas para validar a sugestão.
class _RuleContext {
  _RuleContext(this.rules, List<Category> categories)
    : _categories = {for (final c in categories) c.id: c};

  final List<CategorizationRule> rules;
  final Map<String, Category> _categories;

  /// Categorias do [type] que ainda podem receber lançamentos.
  Set<String> allowedFor(String type) => {
    for (final c in _categories.values)
      if (c.type == type && !c.isArchived) c.id,
  };

  String? nameOf(String id) => _categories[id]?.name;
}

final pdfImportProvider =
    NotifierProvider<PdfImportNotifier, AsyncValue<List<PdfParsedTransaction>>>(
      PdfImportNotifier.new,
    );

/// Provides a cached list of accounts for the account picker in the review screen.
final pdfImportAccountsProvider = FutureProvider<List<Account>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.select(db.accounts).get();
});

/// Creates or returns existing account by name. Used in review screen.
Future<String> resolveOrCreateAccount(
  AppDatabase db,
  List<Account> cached,
  String name, {
  String type = 'checking',
  String color = '#6750A4',
}) async {
  final existing = cached.firstWhere(
    (a) => a.name.toLowerCase() == name.toLowerCase(),
    orElse: () => Account(
      id: '',
      name: name,
      type: type,
      color: color,
      isArchived: false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  );
  if (existing.id.isNotEmpty) return existing.id;

  final newId = 'acc_${const Uuid().v4()}';
  await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          id: newId,
          name: name,
          type: type,
          color: Value(color),
        ),
      );
  return newId;
}
