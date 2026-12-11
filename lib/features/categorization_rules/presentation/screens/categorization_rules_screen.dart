import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/categorization_rules/presentation/providers/categorization_rules_provider.dart';
import 'package:bestfin/features/categorization_rules/presentation/widgets/rule_form_sheet.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Gestão das regras de categorização do usuário: listar, criar, editar,
/// reordenar (prioridade), ativar/desativar, excluir e testar/aplicar às
/// transações existentes.
class CategorizationRulesScreen extends ConsumerWidget {
  const CategorizationRulesScreen({super.key});

  Future<void> _testAndApply(
    BuildContext context,
    WidgetRef ref,
    CategorizationRule rule,
    String categoryName,
  ) async {
    final transactions = await ref
        .read(transactionRepositoryProvider)
        .watchAllTransactions()
        .first;
    if (!context.mounted) return;
    final matching = transactionsMatchingRule(rule, transactions);
    final changing = transactionsMatchingRule(
      rule,
      transactions,
      onlyChanging: true,
    );

    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Testar regra'),
          content: Text(
            matching.isEmpty
                ? 'Nenhuma transação existente casa com esta regra.'
                : '${matching.length} transação(ões) existente(s) casam com '
                      'esta regra. ${changing.isEmpty ? 'Todas já estão em '
                                '"$categoryName".' : '${changing.length} '
                                'está(ão) em outra categoria (ou sem '
                                'categoria) e passaria(m) para '
                                '"$categoryName".'}',
          ),
          actions: [
            AppButton(
              label: 'Fechar',
              variant: AppButtonVariant.text,
              size: AppButtonSize.compact,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            if (changing.isNotEmpty)
              AppButton(
                label: 'Aplicar às existentes',
                size: AppButtonSize.compact,
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
          ],
        );
      },
    );
    if (apply != true || !context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Aplicar às transações existentes?'),
          content: Text(
            '${changing.length} transação(ões) terão a categoria trocada '
            'para "$categoryName". Esta ação não pode ser desfeita '
            'automaticamente.',
          ),
          actions: [
            AppButton(
              label: 'Cancelar',
              variant: AppButtonVariant.text,
              size: AppButtonSize.compact,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            AppButton(
              label: 'Aplicar',
              size: AppButtonSize.compact,
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(categorizationRuleRepositoryProvider)
          .applyCategoryToTransactions([
            for (final tx in changing) tx.id,
          ], rule.categoryId);
      if (!context.mounted) return;
      _showSnack(context, '${changing.length} transação(ões) atualizada(s).');
    } catch (_) {
      if (!context.mounted) return;
      _showSnack(context, 'Não foi possível aplicar a regra.');
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    CategorizationRule rule,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Excluir regra?'),
          content: Text(
            'A regra "${rule.pattern}" deixará de sugerir categorias. '
            'Transações já categorizadas não são alteradas.',
          ),
          actions: [
            AppButton(
              label: 'Cancelar',
              variant: AppButtonVariant.text,
              size: AppButtonSize.compact,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            AppButton(
              label: 'Excluir',
              variant: AppButtonVariant.destructive,
              size: AppButtonSize.compact,
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await ref.read(categorizationRuleRepositoryProvider).deleteRule(rule.id);
  }

  static void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final rulesAsync = ref.watch(categorizationRulesProvider);
    final categories = ref.watch(allFlatCategoriesProvider);
    final categoriesById = <String, CategoryModel>{
      for (final c in categories) c.id: c,
    };

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppPageAppBar(
        title: 'Regras de categorização',
        infoDescription:
            'Crie regras para categorizar automaticamente: quando a descrição '
            'ou o favorecido casar com o texto da regra, a categoria é '
            'sugerida antes de qualquer palpite automático — no lançamento '
            'rápido, no formulário e nas importações.',
        infoFeatures: const [
          'Contém, começa com, igual ou expressão regular',
          'Prioridade por ordem (arraste para reordenar)',
          'Teste e aplicação às transações existentes',
        ],
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Nova regra',
            onPressed: () => showRuleFormSheet(context),
          ),
        ],
      ),
      body: Column(
        children: [
          const _RuleSuggestionsPanel(),
          Expanded(
            child: _buildRules(context, ref, rulesAsync, categoriesById),
          ),
        ],
      ),
    );
  }

  Widget _buildRules(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<CategorizationRule>> rulesAsync,
    Map<String, CategoryModel> categoriesById,
  ) {
    return rulesAsync.when(
      loading: () => const Center(child: AppLoadingIndicator()),
      error: (_, _) =>
          const Center(child: Text('Não foi possível carregar as regras.')),
      data: (rules) {
        if (rules.isEmpty) {
          return EmptyState(
            icon: Icons.rule_rounded,
            title: 'Nenhuma regra ainda',
            description:
                'Ex.: descrição contém "uber" → Transporte. As regras têm '
                'precedência sobre as sugestões automáticas.',
            actionLabel: 'Criar regra',
            onAction: () => showRuleFormSheet(context),
          );
        }
        return ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
          itemCount: rules.length,
          onReorder: (oldIndex, newIndex) {
            final ids = [for (final rule in rules) rule.id];
            final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
            final moved = ids.removeAt(oldIndex);
            ids.insert(target, moved);
            ref.read(categorizationRuleRepositoryProvider).reorder(ids);
          },
          itemBuilder: (context, index) {
            final rule = rules[index];
            final category = categoriesById[rule.categoryId];
            final categoryName = category?.displayName ?? 'Categoria removida';
            return _RuleTile(
              key: ValueKey(rule.id),
              rule: rule,
              position: index + 1,
              category: category,
              categoryName: categoryName,
              onEdit: () => showRuleFormSheet(context, rule: rule),
              onToggle: (value) => ref
                  .read(categorizationRuleRepositoryProvider)
                  .setActive(rule.id, value),
              onTest: () => _testAndApply(context, ref, rule, categoryName),
              onDelete: () => _delete(context, ref, rule),
            );
          },
        );
      },
    );
  }
}

/// Regras sugeridas pelo histórico: descrições recorrentes que caem sempre
/// na mesma categoria e nenhuma regra cobre. Um toque abre o formulário de
/// regra já preenchido.
class _RuleSuggestionsPanel extends ConsumerWidget {
  const _RuleSuggestionsPanel();

  static String _typeLabel(String type) =>
      type == 'income' ? 'receita' : 'despesa';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = ref.watch(ruleSuggestionsProvider).value;
    if (suggestions == null || suggestions.isEmpty) {
      return const SizedBox.shrink();
    }
    final categories = ref.watch(allFlatCategoriesProvider);
    final byId = {for (final c in categories) c.id: c};
    final cs = context.colorScheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      color: cs.secondaryContainer,
      child: ExpansionTile(
        leading: Icon(
          Icons.auto_awesome_rounded,
          color: cs.onSecondaryContainer,
        ),
        title: Text('${suggestions.length} regras sugeridas'),
        subtitle: const Text('Padrões que se repetem no seu histórico'),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          for (final s in suggestions)
            ListTile(
              dense: true,
              title: Text('Contém "${s.pattern}"'),
              subtitle: Text(
                '→ ${byId[s.categoryId]?.displayName ?? '?'} · '
                '${_typeLabel(s.type)} · ${s.count} transações',
              ),
              trailing: const Icon(Icons.add_rounded),
              onTap: () => showRuleFormSheet(
                context,
                prefill: RuleFormPrefill(
                  pattern: s.pattern,
                  transactionType: s.type,
                  categoryId: s.categoryId,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _RuleAction { edit, test, delete }

class _RuleTile extends StatelessWidget {
  const _RuleTile({
    super.key,
    required this.rule,
    required this.position,
    required this.category,
    required this.categoryName,
    required this.onEdit,
    required this.onToggle,
    required this.onTest,
    required this.onDelete,
  });

  final CategorizationRule rule;
  final int position;
  final CategoryModel? category;
  final String categoryName;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTest;
  final VoidCallback onDelete;

  String get _typeLabel => switch (rule.transactionType) {
    'expense' => ' · só despesas',
    'income' => ' · só receitas',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final color = category?.parsedColor ?? cs.onSurfaceVariant;

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 4, 36, 4),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(
            category?.iconData ?? Icons.help_outline_rounded,
            color: color,
            size: 20,
          ),
        ),
        title: Text(
          '${rule.targetField.label} ${rule.matchType.label.toLowerCase()} '
          '"${rule.pattern}"',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: tt.bodyLarge?.copyWith(
            color: rule.isActive ? cs.onSurface : cs.onSurfaceVariant,
          ),
        ),
        subtitle: Text(
          '$positionº · → $categoryName$_typeLabel',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: onEdit,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(value: rule.isActive, onChanged: onToggle),
            PopupMenuButton<_RuleAction>(
              tooltip: 'Mais ações',
              onSelected: (action) {
                switch (action) {
                  case _RuleAction.edit:
                    onEdit();
                  case _RuleAction.test:
                    onTest();
                  case _RuleAction.delete:
                    onDelete();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: _RuleAction.edit, child: Text('Editar')),
                PopupMenuItem(
                  value: _RuleAction.test,
                  child: Text('Testar / aplicar às existentes'),
                ),
                PopupMenuItem(
                  value: _RuleAction.delete,
                  child: Text('Excluir'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
