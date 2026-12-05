import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:bestfin/core/theme/color_schemes.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/transactions/presentation/widgets/amount_input.dart';

/// Item da revisão de importação (PDF ou comprovante).
///
/// Permite ajustar descrição, valor, data e tipo antes de confirmar. Campos
/// marcados em [PdfParsedTransaction.lowConfidence] ficam destacados com a cor
/// de aviso do tema até o usuário editá-los.
class ParsedTransactionTile extends StatefulWidget {
  final PdfParsedTransaction transaction;
  final int index;
  final ValueChanged<bool> onToggle;
  final ValueChanged<String> onDescriptionChanged;
  final ValueChanged<int> onAmountChanged;
  final ValueChanged<DateTime> onDateChanged;
  final ValueChanged<String> onTypeChanged;

  const ParsedTransactionTile({
    super.key,
    required this.transaction,
    required this.index,
    required this.onToggle,
    required this.onDescriptionChanged,
    required this.onAmountChanged,
    required this.onDateChanged,
    required this.onTypeChanged,
  });

  @override
  State<ParsedTransactionTile> createState() => _ParsedTransactionTileState();
}

class _ParsedTransactionTileState extends State<ParsedTransactionTile> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.transaction.description);
  }

  @override
  void didUpdateWidget(covariant ParsedTransactionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final description = widget.transaction.description;
    if (description != _controller.text) {
      _controller.value = TextEditingValue(
        text: description,
        selection: TextSelection.collapsed(offset: description.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = widget.transaction.date;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    widget.onDateChanged(
      DateTime(
        picked.year,
        picked.month,
        picked.day,
        current.hour,
        current.minute,
      ),
    );
  }

  Future<void> _editAmount() async {
    final current = widget.transaction.amountCents;
    await showAdaptiveModal<int>(
      context: context,
      builder: (_) => AmountKeypadSheet(
        initialAmountInCents: current,
        onChanged: widget.onAmountChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final warning =
        Theme.of(context).extension<CustomColors>()?.warning ?? cs.tertiary;
    final tx = widget.transaction;
    final isIncome = tx.type == 'income';
    final amountColor = isIncome
        ? (Theme.of(context).extension<CustomColors>()?.income ?? cs.primary)
        : cs.error;
    final hasAmount = tx.amountCents > 0;
    final lowConfidence = tx.lowConfidence;

    return AnimatedOpacity(
      opacity: tx.selected ? 1.0 : 0.45,
      duration: const Duration(milliseconds: 200),
      child: Card(
        elevation: 0,
        color: tx.selected ? cs.surfaceContainerLow : cs.surfaceContainerLowest,
        margin: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                key: Key('parsed-tile-checkbox-${widget.index}'),
                value: tx.selected,
                onChanged: hasAmount
                    ? (v) => widget.onToggle(v ?? false)
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              Container(
                width: 36,
                height: 36,
                margin: const EdgeInsets.only(top: 2, right: 12),
                decoration: BoxDecoration(
                  color: amountColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isIncome
                      ? Icons.arrow_downward_rounded
                      : Icons.arrow_upward_rounded,
                  color: amountColor,
                  size: 18,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _FieldFrame(
                            highlighted: lowConfidence.contains(
                              ReceiptField.counterparty,
                            ),
                            warning: warning,
                            child: TextField(
                              key: Key(
                                'parsed-tile-description-${widget.index}',
                              ),
                              controller: _controller,
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                              ),
                              onChanged: widget.onDescriptionChanged,
                            ),
                          ),
                        ),
                        if (tx.origin == ImportOrigin.ocr) ...[
                          const SizedBox(width: 8),
                          const _OcrBadge(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.start,
                      children: [
                        _FieldFrame(
                          highlighted: lowConfidence.contains(
                            ReceiptField.type,
                          ),
                          warning: warning,
                          child: SegmentedButton<String>(
                            key: Key('parsed-tile-type-${widget.index}'),
                            segments: const [
                              ButtonSegment<String>(
                                value: 'expense',
                                icon: Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 16,
                                ),
                                label: Text('Despesa'),
                              ),
                              ButtonSegment<String>(
                                value: 'income',
                                icon: Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 16,
                                ),
                                label: Text('Receita'),
                              ),
                            ],
                            selected: {isIncome ? 'income' : 'expense'},
                            showSelectedIcon: false,
                            style: ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const WidgetStatePropertyAll(
                                EdgeInsets.symmetric(horizontal: 10),
                              ),
                              textStyle: WidgetStatePropertyAll(tt.labelMedium),
                            ),
                            onSelectionChanged: (selection) =>
                                widget.onTypeChanged(selection.first),
                          ),
                        ),
                        _FieldFrame(
                          highlighted: lowConfidence.contains(
                            ReceiptField.date,
                          ),
                          warning: warning,
                          child: InkWell(
                            key: Key('parsed-tile-date-${widget.index}'),
                            onTap: _pickDate,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.calendar_today_rounded,
                                    size: 16,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    DateFormat('dd/MM/yyyy').format(tx.date),
                                    style: tt.labelLarge?.copyWith(
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        _FieldFrame(
                          highlighted: lowConfidence.contains(
                            ReceiptField.amount,
                          ),
                          warning: warning,
                          child: InkWell(
                            key: Key('parsed-tile-amount-${widget.index}'),
                            onTap: _editAmount,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.payments_rounded,
                                    size: 16,
                                    color: amountColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    hasAmount
                                        ? CurrencyFormatter.formatCents(
                                            tx.amountCents,
                                            ignoreVisibility: true,
                                          )
                                        : 'Sem valor',
                                    style: tt.labelLarge?.copyWith(
                                      color: amountColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (tx.duplicateOf != null)
                      _NoticeRow(
                        icon: Icons.history_rounded,
                        color: warning,
                        text: tx.duplicateOfDate == null
                            ? 'Já importado anteriormente'
                            : 'Já importado em '
                                  '${DateFormat('dd/MM/yyyy').format(tx.duplicateOfDate!)}',
                      ),
                    if (tx.possibleDuplicateOf != null)
                      _NoticeRow(
                        icon: Icons.copy_all_rounded,
                        color: warning,
                        text: 'Possível duplicata de uma transação existente',
                      ),
                    if (tx.ruleCategoryId != null)
                      _NoticeRow(
                        key: Key('parsed-tile-rule-${widget.index}'),
                        icon: Icons.rule_rounded,
                        color: cs.primary,
                        text: '${tx.ruleCategoryName ?? 'Categoria'} · regra',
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

/// Moldura de campo editável; quando [highlighted], usa a cor de aviso do
/// tema, ícone e o texto "Confira".
class _FieldFrame extends StatelessWidget {
  final bool highlighted;
  final Color warning;
  final Widget child;

  const _FieldFrame({
    required this.highlighted,
    required this.warning,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: highlighted
                ? warning.withValues(alpha: 0.10)
                : cs.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: highlighted ? warning : Colors.transparent,
            ),
          ),
          child: child,
        ),
        if (highlighted)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 14, color: warning),
                const SizedBox(width: 4),
                Text(
                  'Confira',
                  style: tt.labelSmall?.copyWith(
                    color: warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OcrBadge extends StatelessWidget {
  const _OcrBadge();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.document_scanner_rounded,
            size: 14,
            color: cs.onTertiaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            'Lido por OCR',
            style: tt.labelSmall?.copyWith(
              color: cs.onTertiaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _NoticeRow({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: tt.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
