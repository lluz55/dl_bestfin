import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/category_picker.dart';
import 'package:bestfin/core/widgets/entity_autocomplete.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';
import 'package:bestfin/features/categorization_rules/presentation/providers/categorization_rules_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Valores iniciais para criar uma regra a partir de uma transação existente.
class RuleFormPrefill {
  const RuleFormPrefill({
    required this.pattern,
    this.transactionType,
    this.categoryId,
    this.entityId,
  });

  final String pattern;
  final String? transactionType;
  final String? categoryId;
  final String? entityId;
}

/// Abre o formulário de regra no padrão de modal do app. Retorna `true`
/// quando a regra foi salva.
Future<bool> showRuleFormSheet(
  BuildContext context, {
  CategorizationRule? rule,
  RuleFormPrefill? prefill,
}) async {
  final saved = await showAdaptiveModal<bool>(
    context: context,
    maxHeightFraction: 0.9,
    builder: (_) => RuleFormSheet(rule: rule, prefill: prefill),
  );
  return saved ?? false;
}

class RuleFormSheet extends ConsumerStatefulWidget {
  const RuleFormSheet({super.key, this.rule, this.prefill});

  final CategorizationRule? rule;
  final RuleFormPrefill? prefill;

  @override
  ConsumerState<RuleFormSheet> createState() => _RuleFormSheetState();
}

class _RuleFormSheetState extends ConsumerState<RuleFormSheet> {
  late final TextEditingController _patternController;
  late RuleMatchType _matchType;
  late RuleTargetField _targetField;
  String? _transactionType;
  String? _categoryId;
  String? _entityId;
  String? _patternError;
  String? _testResult;
  bool _saving = false;

  bool get _isEditing => widget.rule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    final prefill = widget.prefill;
    _patternController = TextEditingController(
      text: rule?.pattern ?? prefill?.pattern ?? '',
    );
    _matchType = rule?.matchType ?? RuleMatchType.contains;
    _targetField = rule?.targetField ?? RuleTargetField.description;
    _transactionType = rule?.transactionType ?? prefill?.transactionType;
    _categoryId = rule?.categoryId ?? prefill?.categoryId;
    _entityId = rule?.entityId ?? prefill?.entityId;
  }

  @override
  void dispose() {
    _patternController.dispose();
    super.dispose();
  }

  CategorizationRule _draft() {
    final now = DateTime.now();
    return CategorizationRule(
      id: widget.rule?.id ?? '',
      pattern: _patternController.text.trim(),
      matchType: _matchType,
      targetField: _targetField,
      transactionType: _transactionType,
      categoryId: _categoryId ?? '',
      entityId: _entityId,
      priority: widget.rule?.priority ?? 0,
      isActive: widget.rule?.isActive ?? true,
      createdAt: widget.rule?.createdAt ?? now,
      updatedAt: now,
    );
  }

  bool _validate() {
    final error = validateRulePattern(_patternController.text, _matchType);
    setState(() => _patternError = error);
    if (error != null) return false;
    if (_categoryId == null) {
      _showSnack('Escolha a categoria que a regra deve aplicar.');
      return false;
    }
    return true;
  }

  Future<void> _pickCategory() async {
    final picked = await showCategoryPicker(
      context,
      typeFilter: _transactionType,
      selectedCategoryId: _categoryId,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _categoryId = picked.id;
      // Categoria tem tipo próprio: a regra passa a valer só para ele.
      if (picked.type == 'income' || picked.type == 'expense') {
        _transactionType = picked.type;
      }
    });
  }

  Future<void> _test() async {
    final error = validateRulePattern(_patternController.text, _matchType);
    setState(() => _patternError = error);
    if (error != null) return;
    final transactions = await ref
        .read(transactionRepositoryProvider)
        .watchAllTransactions()
        .first;
    if (!mounted) return;
    final matches = transactionsMatchingRule(_draft(), transactions);
    setState(() {
      _testResult = matches.isEmpty
          ? 'Nenhuma transação existente casa com esta regra.'
          : matches.length == 1
          ? '1 transação existente casa com esta regra.'
          : '${matches.length} transações existentes casam com esta regra.';
    });
  }

  Future<void> _save() async {
    if (_saving || !_validate()) return;
    setState(() => _saving = true);
    final repository = ref.read(categorizationRuleRepositoryProvider);
    try {
      if (_isEditing) {
        await repository.updateRule(_draft());
      } else {
        await repository.createRule(
          pattern: _patternController.text,
          matchType: _matchType,
          targetField: _targetField,
          transactionType: _transactionType,
          categoryId: _categoryId!,
          entityId: _entityId,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _patternError = e.message?.toString());
    } catch (_) {
      if (!mounted) return;
      _showSnack('Não foi possível salvar a regra.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final categories = ref.watch(allFlatCategoriesProvider);
    final entities = ref.watch(allEntitiesProvider).value ?? const [];
    final category = categories.where((c) => c.id == _categoryId).firstOrNull;
    final entityStillExists =
        _entityId == null || entities.any((e) => e.id == _entityId);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEditing ? 'Editar regra' : 'Nova regra',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Quando o texto casar, a categoria é sugerida antes de qualquer '
              'palpite automático.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<RuleTargetField>(
              initialValue: _targetField,
              decoration: const InputDecoration(labelText: 'Campo'),
              items: [
                for (final field in RuleTargetField.values)
                  DropdownMenuItem(value: field, child: Text(field.label)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _targetField = value;
                  _testResult = null;
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RuleMatchType>(
              initialValue: _matchType,
              decoration: const InputDecoration(labelText: 'Condição'),
              items: [
                for (final type in RuleMatchType.values)
                  DropdownMenuItem(value: type, child: Text(type.label)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _matchType = value;
                  _patternError = null;
                  _testResult = null;
                });
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _patternController,
              maxLength: kRulePatternMaxLength,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: _matchType == RuleMatchType.regex
                    ? 'Expressão regular'
                    : 'Texto',
                hintText: _matchType == RuleMatchType.regex
                    ? r'ex.: ^uber\s*\*'
                    : 'ex.: uber',
                helperText: _matchType == RuleMatchType.regex
                    ? 'Não diferencia maiúsculas.'
                    : 'Não diferencia maiúsculas nem acentos.',
                errorText: _patternError,
                counterText: '',
              ),
              onChanged: (_) {
                if (_patternError != null || _testResult != null) {
                  setState(() {
                    _patternError = null;
                    _testResult = null;
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _transactionType,
              decoration: const InputDecoration(labelText: 'Tipo de transação'),
              items: const [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Despesas e receitas'),
                ),
                DropdownMenuItem<String?>(
                  value: 'expense',
                  child: Text('Só despesas'),
                ),
                DropdownMenuItem<String?>(
                  value: 'income',
                  child: Text('Só receitas'),
                ),
              ],
              onChanged: (value) {
                setState(() {
                  _transactionType = value;
                  _testResult = null;
                  // Categoria de outro tipo deixa de fazer sentido.
                  if (value != null &&
                      category != null &&
                      category.type != value) {
                    _categoryId = null;
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                category?.iconData ?? Icons.category_outlined,
                color: category?.parsedColor ?? cs.onSurfaceVariant,
              ),
              title: Text(category?.displayName ?? 'Selecionar categoria'),
              subtitle: const Text('Categoria aplicada'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickCategory,
            ),
            if (entities.isNotEmpty) ...[
              const SizedBox(height: 4),
              DropdownButtonFormField<String?>(
                initialValue: entityStillExists ? _entityId : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Favorecido/pagador aplicado (opcional)',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Não definir'),
                  ),
                  for (final entity in entities)
                    DropdownMenuItem<String?>(
                      value: entity.id,
                      child: Text(entity.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() => _entityId = value),
              ),
            ],
            if (_testResult != null) ...[
              const SizedBox(height: 12),
              Text(
                _testResult!,
                style: tt.bodyMedium?.copyWith(color: cs.primary),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Testar',
                    icon: Icons.rule_rounded,
                    variant: AppButtonVariant.outlined,
                    expanded: true,
                    onPressed: _saving ? null : _test,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: 'Salvar',
                    expanded: true,
                    loading: _saving,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
