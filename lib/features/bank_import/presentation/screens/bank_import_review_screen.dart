import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/category_picker.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/presentation/providers/bank_import_provider.dart';
import 'package:bestfin/features/bank_import/presentation/widgets/edit_statement_entry_sheet.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';

/// Revisão da importação de extrato: nada é gravado até o usuário confirmar.
/// Duplicatas vêm desmarcadas e sinalizadas; a categoria sugerida (regra do
/// usuário ou histórico) pode ser trocada por linha.
class BankImportReviewScreen extends ConsumerStatefulWidget {
  const BankImportReviewScreen({super.key});

  @override
  ConsumerState<BankImportReviewScreen> createState() =>
      _BankImportReviewScreenState();
}

class _BankImportReviewScreenState
    extends ConsumerState<BankImportReviewScreen> {
  bool _isImporting = false;

  Future<void> _confirm() async {
    setState(() => _isImporting = true);
    try {
      final count = await ref.read(bankImportProvider.notifier).commit();
      if (!mounted) return;
      if (count == 0) {
        _showSnack('Selecione ao menos um lançamento.', error: true);
        return;
      }
      _showSnack('$count transações importadas com sucesso!');
      context.pop(true);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      _showSnack('Não foi possível importar: ${e.message}', error: true);
    } catch (_) {
      if (!mounted) return;
      _showSnack(
        'Não foi possível importar. Nenhuma transação foi gravada.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _pickCategory(int index, BankImportRow row) async {
    final picked = await showCategoryPicker(
      context,
      typeFilter: row.entry.type,
      selectedCategoryId: row.categoryId,
    );
    if (picked == null || !mounted) return;
    ref.read(bankImportProvider.notifier).setCategory(index, picked.id);
  }

  Future<void> _editRow(int index, BankImportRow row) async {
    await showAdaptiveModal<void>(
      context: context,
      builder: (_) => EditStatementEntrySheet(
        entry: row.entry,
        onSave: (edited) =>
            ref.read(bankImportProvider.notifier).updateEntry(index, edited),
      ),
    );
  }

  void _showSnack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error
            ? context.colorScheme.error
            : context.customColors.income,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final state = ref.watch(bankImportProvider);
    final rows = state.rows;
    final categories = ref.watch(allFlatCategoriesProvider);
    final categoriesById = <String, CategoryModel>{
      for (final c in categories) c.id: c,
    };

    final selectedCount = state.selectedCount;
    final duplicateCount = rows.where((row) => row.isDuplicate).length;
    final selectable = rows.where(
      (row) => !row.isDuplicate && !row.needsAttention,
    );
    final allSelected =
        selectable.isNotEmpty && selectable.every((row) => row.selected);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppPageAppBar(
        title: 'Revisar extrato',
        infoDescription:
            'Confira os lançamentos lidos do extrato antes de importar. '
            'Duplicatas vêm desmarcadas; toque na categoria para trocá-la.',
        infoFeatures: const [
          'Duplicatas detectadas e desmarcadas',
          'Categoria sugerida por regra ou histórico',
          'Gravação tudo-ou-nada',
        ],
        actions: [
          TextButton(
            onPressed: rows.isEmpty
                ? null
                : () => ref
                      .read(bankImportProvider.notifier)
                      .setAllSelected(!allSelected),
            child: Text(
              allSelected ? 'Desmarcar tudo' : 'Marcar tudo',
              style: TextStyle(color: cs.primary),
            ),
          ),
        ],
      ),
      body: rows.isEmpty
          ? const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Nenhum lançamento para revisar',
              description: 'Volte e escolha um arquivo de extrato.',
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Chip(
                        avatar: Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: cs.primary,
                        ),
                        label: Text(
                          '$selectedCount de ${rows.length} selecionadas',
                          style: tt.labelMedium,
                        ),
                        backgroundColor: cs.primaryContainer.withValues(
                          alpha: 0.4,
                        ),
                        side: BorderSide.none,
                      ),
                      if (duplicateCount > 0)
                        Chip(
                          avatar: Icon(
                            Icons.content_copy_rounded,
                            size: 16,
                            color: context.customColors.warning,
                          ),
                          label: Text(
                            '$duplicateCount possível(is) duplicata(s)',
                            style: tt.labelMedium,
                          ),
                          side: BorderSide.none,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                    itemCount: rows.length,
                    itemBuilder: (_, index) {
                      final row = rows[index];
                      return _ImportRowTile(
                        row: row,
                        category: categoriesById[row.categoryId],
                        onToggle: () => ref
                            .read(bankImportProvider.notifier)
                            .toggleRow(index),
                        onPickCategory: () => _pickCategory(index, row),
                        onEdit: () => _editRow(index, row),
                      );
                    },
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: AppButton(
            label: _isImporting
                ? 'Importando...'
                : 'Importar $selectedCount transações',
            icon: Icons.download_done_rounded,
            expanded: true,
            loading: _isImporting,
            onPressed: !_isImporting && selectedCount > 0 ? _confirm : null,
          ),
        ),
      ),
    );
  }
}

class _ImportRowTile extends StatelessWidget {
  const _ImportRowTile({
    required this.row,
    required this.category,
    required this.onToggle,
    required this.onPickCategory,
    required this.onEdit,
  });

  final BankImportRow row;
  final CategoryModel? category;
  final VoidCallback onToggle;
  final VoidCallback onPickCategory;
  final VoidCallback onEdit;

  String? get _notice {
    final date = row.duplicateOfDate;
    final when = date == null ? '' : ' em ${DateFormatter.formatDate(date)}';
    switch (row.duplicateStatus) {
      case ImportDuplicateStatus.alreadyImported:
        return 'Já importado$when';
      case ImportDuplicateStatus.probable:
        return 'Provável duplicata de um lançamento$when';
      case ImportDuplicateStatus.none:
        return row.needsAttention
            ? 'Crédito no cartão (pagamento ou estorno) — confira antes de '
                  'importar'
            : null;
    }
  }

  String get _categoryLabel {
    final name = category?.displayName;
    if (name == null) return 'Sem categoria';
    return switch (row.categorySource) {
      ImportCategorySource.rule => '$name · regra',
      ImportCategorySource.prediction => '$name · sugestão',
      _ => name,
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final colors = context.customColors;
    final entry = row.entry;
    final isIncome = entry.type == 'income';
    final notice = _notice;

    return Card(
      elevation: 0,
      color: row.selected ? cs.surfaceContainerLow : cs.surfaceContainerLowest,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(value: row.selected, onChanged: (_) => onToggle()),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyLarge?.copyWith(
                              color: row.selected
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${isIncome ? '+' : '-'} '
                          '${CurrencyFormatter.formatCents(entry.amountCents, ignoreVisibility: true)}',
                          style: tt.titleSmall?.copyWith(
                            color: isIncome ? colors.income : colors.expense,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          DateFormatter.formatDate(entry.date),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: ActionChip(
                            avatar: Icon(
                              category?.iconData ?? Icons.category_outlined,
                              size: 16,
                              color: category?.parsedColor,
                            ),
                            label: Text(
                              _categoryLabel,
                              overflow: TextOverflow.ellipsis,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: onPickCategory,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Editar lançamento',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: onEdit,
                        ),
                      ],
                    ),
                    if (notice != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 14,
                              color: colors.warning,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                notice,
                                style: tt.labelMedium?.copyWith(
                                  color: colors.warning,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
