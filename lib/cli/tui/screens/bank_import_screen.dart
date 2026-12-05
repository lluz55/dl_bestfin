import 'dart:io';

import 'package:bestfin/cli/tui/screens/base.dart';
import 'package:bestfin/cli/tui/term.dart';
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
import 'package:bestfin/features/transactions/domain/usecases/create_transactions_bulk.dart';

/// Importação de extrato OFX/CSV (task 87): mesmo pipeline da GUI — leitura
/// validada, deduplicação por FITID/hash e por semelhança, categoria pelas
/// regras do usuário e gravação tudo-ou-nada.
class BankImportScreen extends Screen {
  BankImportScreen(super.ctx);

  @override
  String get title => 'Importar extrato (OFX/CSV)';

  @override
  Future<void> run() async {
    Term.clear();
    Term.header(title);
    Term.writeln();
    Term.writeln(
      '  ${Term.gray}OFX 1.x/2.x ou CSV do banco (até 5 MB). Nada é gravado '
      'antes da confirmação.${Term.reset}',
    );
    Term.writeln();

    final path = Term.input('Caminho do arquivo:', allowEmpty: false);
    if (path == null || path.trim().isEmpty) return;
    final file = File(_expandHome(path.trim()));
    if (!file.existsSync()) {
      Term.error('Arquivo não encontrado: ${file.path}');
      Term.pause();
      return;
    }

    final (format, parsed) = _parse(file);
    if (parsed == null || format == null) return;

    Term.writeln();
    Term.writeln(
      '  ${format.label}: ${parsed.entries.length} lançamento(s) válido(s)'
      '${parsed.skippedCount > 0 ? ', ${parsed.skippedCount} linha(s) ignorada(s)' : ''}.',
    );
    for (final warning in parsed.warnings.take(5)) {
      Term.writeln('  ${Term.yellow}!${Term.reset} $warning');
    }
    Term.writeln();
    if (parsed.entries.isEmpty) {
      Term.error('Nenhum lançamento válido encontrado no arquivo.');
      Term.pause();
      return;
    }

    final destination = await _pickDestination(parsed.isCreditCard);
    if (destination == null) return;

    final resolved = await ResolveBankImportDuplicates(
      DbBankImportLookup(ctx.db.transactionsDao),
    )(parsed.entries, destination);
    final rows = await _withRuleCategories(resolved);

    final picked = pickMulti<BankImportRow>(
      'Lançamentos (${rows.length})',
      rows,
      _render,
      initial: {
        for (var i = 0; i < rows.length; i++)
          if (rows[i].selected) i,
      },
    );
    if (picked == null || picked.isEmpty) return;

    final chosen = picked.toSet();
    final finalRows = [
      for (var i = 0; i < rows.length; i++)
        rows[i].copyWith(selected: chosen.contains(i)),
    ];

    Term.writeln();
    if (!Term.confirm(
      'Importar ${picked.length} lançamento(s)?',
      defaultYes: true,
    )) {
      return;
    }

    await guard(() async {
      await CommitBankImport(CreateTransactionsBulk(ctx.transactions))(
        rows: finalRows,
        destination: destination,
        format: format,
      );
    }, successMessage: '${picked.length} lançamento(s) importado(s).');
  }

  /// Lê o arquivo; o formato é decidido pelo conteúdo, como na GUI. Para CSV,
  /// mostra o mapeamento detectado e oferece inverter o sinal.
  (BankStatementFormat?, BankStatementParseResult?) _parse(File file) {
    try {
      final content = decodeStatementBytes(file.readAsBytesSync());
      if (OfxParser.looksLikeOfx(content)) {
        return (BankStatementFormat.ofx, const OfxParser().parse(content));
      }
      const parser = CsvStatementParser();
      final table = parser.readTable(content);
      var mapping = parser.detectMapping(table);
      final problem = mapping.validate(table.columnCount);
      if (problem != null) {
        Term.error(
          '$problem Use a importação de extrato do app para mapear as '
          'colunas manualmente.',
        );
        Term.pause();
        return (null, null);
      }
      Term.writeln();
      Term.writeln(
        '  ${Term.gray}CSV detectado: separador "${table.delimiter}", '
        'decimal "${mapping.decimalSeparator}", '
        '${mapping.usesSplitColumns ? 'débito/crédito em colunas separadas' : 'valor em coluna única'}.'
        '${Term.reset}',
      );
      if (Term.confirm(
        'Valores positivos são despesas (ex.: fatura de cartão)?',
      )) {
        mapping = mapping.copyWith(invertSign: true);
      }
      return (BankStatementFormat.csv, parser.parse(table, mapping));
    } on BankImportException catch (e) {
      Term.error(e.message);
    } on FileSystemException catch (e) {
      Term.error('Não foi possível ler o arquivo: ${e.message}');
    }
    Term.pause();
    return (null, null);
  }

  Future<BankImportDestination?> _pickDestination(bool suggestCard) async {
    final cards = await (ctx.db.select(
      ctx.db.creditCards,
    )..where((c) => c.isArchived.equals(false))).get();
    var useCard = false;
    if (cards.isNotEmpty) {
      final i = Term.select(
        'Destino',
        items: const ['Conta', 'Cartão de crédito'],
        initialIndex: suggestCard ? 1 : 0,
        subtitle: suggestCard ? 'o arquivo parece ser de cartão' : null,
      );
      if (i == null) return null;
      useCard = i == 1;
    }
    if (useCard) {
      final card = Term.pick('Cartão de destino', cards, (c) => c.name);
      if (card == null) return null;
      return BankImportDestination(
        accountId: card.accountId,
        creditCardId: card.id,
      );
    }
    final account = await pickAccount('Conta de destino');
    if (account == null) return null;
    return BankImportDestination(accountId: account.id);
  }

  /// Categoria pela primeira regra do usuário que casar (task 86).
  Future<List<BankImportRow>> _withRuleCategories(
    List<BankImportRow> rows,
  ) async {
    final rules = await ctx.categorizationRules.getRules();
    if (rules.isEmpty) return rows;
    final categories = await ctx.rawCategories();
    return [
      for (final row in rows)
        _ruleFor(row, rules, {
          for (final c in categories)
            if (c.type == row.entry.type) c.id,
        }),
    ];
  }

  BankImportRow _ruleFor(
    BankImportRow row,
    List<CategorizationRule> rules,
    Set<String> allowed,
  ) {
    final match = applyRules(
      rules,
      description: row.entry.description,
      type: row.entry.type,
      allowedCategoryIds: allowed,
    );
    if (match == null) return row;
    return row.copyWith(
      categoryId: match.categoryId,
      categorySource: ImportCategorySource.rule,
    );
  }

  static String _render(BankImportRow row) {
    final entry = row.entry;
    final sign = entry.type == 'income' ? '+' : '-';
    final flag = switch (row.duplicateStatus) {
      ImportDuplicateStatus.alreadyImported =>
        ' ${Term.yellow}já importado${Term.reset}',
      ImportDuplicateStatus.probable =>
        ' ${Term.yellow}provável duplicata${Term.reset}',
      ImportDuplicateStatus.none =>
        row.needsAttention
            ? ' ${Term.yellow}crédito no cartão${Term.reset}'
            : '',
    };
    return '${Term.formatDate(entry.date)}  ${Term.pad(entry.description, 34)} '
        '${Term.padLeft('$sign${Term.formatMoney(entry.amountCents)}', 16)}'
        '${row.categorySource == ImportCategorySource.rule ? ' ${Term.gray}regra${Term.reset}' : ''}'
        '$flag';
  }

  static String _expandHome(String path) {
    if (!path.startsWith('~')) return path;
    final home = Platform.environment['HOME'];
    if (home == null) return path;
    return '$home${path.substring(1)}';
  }
}
