import 'package:bestfin/cli/tui/screens/base.dart';
import 'package:bestfin/cli/tui/term.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';

/// Regras de categorização (task 86): listar na ordem de avaliação, criar,
/// editar, ativar/desativar, reordenar, testar, aplicar às existentes e
/// excluir — o mesmo repositório da tela da GUI.
class CategorizationRulesScreen extends Screen {
  CategorizationRulesScreen(super.ctx);

  @override
  String get title => 'Regras de categorização';

  @override
  Future<void> run() async {
    while (true) {
      final rules = await ctx.categorizationRules.getRules();
      final categories = {
        for (final c in await ctx.rawCategories(includeArchived: true)) c.id: c,
      };

      final items = rules
          .map(
            (r) =>
                '${r.isActive ? ' ' : '${Term.gray}×'} '
                '${Term.pad(_describe(r), 40)} → '
                '${Term.pad(categories[r.categoryId]?.name ?? '?', 20)}'
                '${Term.reset}',
          )
          .toList();

      final active = rules.where((r) => r.isActive).length;
      final choice = listMenu(
        title,
        items: items,
        subtitle:
            '${rules.length} regra(s) • $active ativa(s) • a primeira que '
            'casa vence',
        emptyMessage: 'Nenhuma regra. Aperte "n" para criar.',
        actions: const [
          TermAction('n', 'nova'),
          TermAction('e', 'editar'),
          TermAction('a', 'ativar/desativar'),
          TermAction('k', 'subir'),
          TermAction('j', 'descer'),
          TermAction('t', 'testar/aplicar'),
          TermAction('d', 'excluir'),
        ],
      );
      if (choice == null) return;

      final (key, i) = choice;
      final rule = i >= 0 && i < rules.length ? rules[i] : null;
      switch (key) {
        case 'n':
          await _edit(null);
        case 'e':
          if (rule != null) await _edit(rule);
        case 'a':
          if (rule != null) {
            await guard(
              () => ctx.categorizationRules.setActive(rule.id, !rule.isActive),
            );
          }
        case 'k':
          if (rule != null) await _move(rules, i, -1);
        case 'j':
          if (rule != null) await _move(rules, i, 1);
        case 't':
          if (rule != null) await _test(rule, categories[rule.categoryId]);
        case 'd':
          if (rule != null) await _delete(rule);
        case '':
          if (rule != null) _detail(rule, categories);
      }
    }
  }

  static String _describe(CategorizationRule r) =>
      '${r.targetField.label} ${r.matchType.label.toLowerCase()} '
      '"${r.pattern}"';

  static String _typeLabel(String? type) => switch (type) {
    'income' => 'Receitas',
    'expense' => 'Despesas',
    _ => 'Receitas e despesas',
  };

  void _detail(CategorizationRule r, Map<String, Category> categories) {
    Term.pager('Regra', [
      '',
      '  ${Term.bold}${_describe(r)}${Term.reset}',
      '',
      '  Categoria:  ${categories[r.categoryId]?.name ?? r.categoryId}',
      '  Vale para:  ${_typeLabel(r.transactionType)}',
      '  Ativa:      ${r.isActive ? 'sim' : 'não'}',
      '  Prioridade: ${r.priority}',
      '  ID:         ${Term.gray}${r.id}${Term.reset}',
      '',
    ]);
  }

  /// Cria ([rule] nulo) ou edita uma regra.
  Future<void> _edit(CategorizationRule? rule) async {
    Term.clear();
    Term.header(rule == null ? 'Nova regra' : 'Editar regra');
    Term.writeln();

    final target = Term.pick<RuleTargetField>(
      'Procurar em',
      RuleTargetField.values,
      (f) => f.label,
      initialIndex: RuleTargetField.values.indexOf(
        rule?.targetField ?? RuleTargetField.description,
      ),
    );
    if (target == null) return;

    final matchType = Term.pick<RuleMatchType>(
      'Comparação',
      RuleMatchType.values,
      (m) => m.label,
      initialIndex: RuleMatchType.values.indexOf(
        rule?.matchType ?? RuleMatchType.contains,
      ),
    );
    if (matchType == null) return;

    String? pattern;
    while (true) {
      pattern = Term.input(
        'Padrão:',
        initial: pattern ?? rule?.pattern ?? '',
        allowEmpty: false,
      );
      if (pattern == null) return;
      final problem = validateRulePattern(pattern, matchType);
      if (problem == null) break;
      Term.error(problem);
    }

    const types = <String?>[null, 'expense', 'income'];
    final typeIndex = Term.select(
      'Vale para',
      items: types.map(_typeLabel).toList(),
      initialIndex: types.indexOf(rule?.transactionType),
    );
    if (typeIndex == null) return;
    final transactionType = types[typeIndex];

    final categoryList = await ctx.rawCategories(type: transactionType);
    final category = Term.pick<Category>('Categoria', [
      for (final c in categoryList)
        if (c.type != 'transfer') c,
    ], (c) => '${c.name}  ${Term.gray}${c.type}${Term.reset}');
    if (category == null) return;

    final trimmed = pattern.trim();
    await guard(() async {
      if (rule == null) {
        await ctx.categorizationRules.createRule(
          pattern: trimmed,
          matchType: matchType,
          targetField: target,
          transactionType: transactionType,
          categoryId: category.id,
        );
      } else {
        await ctx.categorizationRules.updateRule(
          rule.copyWith(
            pattern: trimmed,
            matchType: matchType,
            targetField: target,
            transactionType: transactionType,
            clearTransactionType: transactionType == null,
            categoryId: category.id,
          ),
        );
      }
    }, successMessage: rule == null ? 'Regra criada.' : 'Regra atualizada.');
  }

  /// Troca a regra de posição com a vizinha ([delta] = -1 sobe, 1 desce).
  Future<void> _move(
    List<CategorizationRule> rules,
    int index,
    int delta,
  ) async {
    final target = index + delta;
    if (target < 0 || target >= rules.length) return;
    final ids = rules.map((r) => r.id).toList();
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await guard(() => ctx.categorizationRules.reorder(ids));
  }

  /// Mostra quantas transações a regra pegaria e oferece aplicar às que
  /// mudariam de categoria.
  Future<void> _test(CategorizationRule rule, Category? category) async {
    final transactions = await ctx.transactions.watchAllTransactions().first;
    final matching = transactionsMatchingRule(rule, transactions);
    final changing = transactionsMatchingRule(
      rule,
      transactions,
      onlyChanging: true,
    );

    Term.clear();
    Term.header('Testar regra', subtitle: _describe(rule));
    Term.writeln();
    Term.writeln('  Casam com a regra:       ${matching.length}');
    Term.writeln('  Mudariam de categoria:   ${changing.length}');
    Term.writeln();
    for (final tx in matching.take(10)) {
      Term.writeln(
        '  ${Term.formatDate(tx.date)}  ${Term.pad(tx.description, 40)}',
      );
    }
    if (matching.length > 10) {
      Term.writeln(
        '  ${Term.gray}… e mais ${matching.length - 10}${Term.reset}',
      );
    }
    Term.writeln();

    if (changing.isEmpty) {
      Term.pause();
      return;
    }
    if (!Term.confirm(
      'Aplicar "${category?.name ?? rule.categoryId}" às ${changing.length} '
      'transação(ões)?',
    )) {
      return;
    }
    await guard(
      () => ctx.categorizationRules.applyCategoryToTransactions(
        changing.map((t) => t.id).toList(),
        rule.categoryId,
      ),
      successMessage: '${changing.length} transação(ões) atualizada(s).',
    );
  }

  Future<void> _delete(CategorizationRule rule) async {
    if (!Term.confirm('Excluir a regra ${_describe(rule)}?')) return;
    await guard(
      () => ctx.categorizationRules.deleteRule(rule.id),
      successMessage: 'Regra excluída.',
    );
  }
}
