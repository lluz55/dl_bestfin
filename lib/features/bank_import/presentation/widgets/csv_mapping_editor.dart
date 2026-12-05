import 'package:flutter/material.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/features/bank_import/domain/parsers/csv_statement_parser.dart';

/// Ajuste do mapeamento de colunas de um CSV bancário. Parte da
/// auto-detecção e chama [onChanged] a cada alteração — o chamador
/// reprocessa o arquivo e mostra o novo resultado.
class CsvMappingEditor extends StatelessWidget {
  const CsvMappingEditor({
    super.key,
    required this.table,
    required this.mapping,
    required this.onChanged,
  });

  final CsvTable table;
  final CsvColumnMapping mapping;
  final ValueChanged<CsvColumnMapping> onChanged;

  /// Rótulo de uma coluna: o cabeçalho, quando existe, ou uma amostra.
  String _columnLabel(int column) {
    String cellAt(int rowIndex) {
      if (rowIndex >= table.rows.length) return '';
      final row = table.rows[rowIndex];
      return column < row.length ? row[column] : '';
    }

    final header = mapping.hasHeader ? cellAt(0) : '';
    final sample = cellAt(mapping.hasHeader ? 1 : 0);
    final text = header.isNotEmpty ? header : sample;
    final short = text.length > 28 ? '${text.substring(0, 28)}…' : text;
    return short.isEmpty ? 'Coluna ${column + 1}' : '${column + 1}. $short';
  }

  List<DropdownMenuItem<int?>> _columnItems({bool optional = false}) {
    return [
      if (optional)
        const DropdownMenuItem<int?>(value: null, child: Text('Não usar')),
      for (var c = 0; c < table.columnCount; c++)
        DropdownMenuItem<int?>(
          value: c,
          child: Text(_columnLabel(c), overflow: TextOverflow.ellipsis),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tt = context.textTheme;
    final cs = context.colorScheme;
    final split = mapping.usesSplitColumns;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Detectamos as colunas automaticamente. Ajuste se a prévia da '
          'revisão não estiver correta.',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Primeira linha é cabeçalho'),
          value: mapping.hasHeader,
          onChanged: (value) => onChanged(mapping.copyWith(hasHeader: value)),
        ),
        DropdownButtonFormField<int?>(
          key: ValueKey('date-${mapping.dateColumn}'),
          initialValue: mapping.dateColumn,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Data'),
          items: _columnItems(),
          onChanged: (value) {
            if (value != null) onChanged(mapping.copyWith(dateColumn: value));
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<CsvDateFormat>(
          key: ValueKey('format-${mapping.dateFormat}'),
          initialValue: mapping.dateFormat,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Formato da data'),
          items: [
            for (final format in CsvDateFormat.values)
              DropdownMenuItem(value: format, child: Text(format.label)),
          ],
          onChanged: (value) {
            if (value != null) onChanged(mapping.copyWith(dateFormat: value));
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          key: ValueKey('description-${mapping.descriptionColumn}'),
          initialValue: mapping.descriptionColumn,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Descrição'),
          items: _columnItems(),
          onChanged: (value) {
            if (value != null) {
              onChanged(mapping.copyWith(descriptionColumn: value));
            }
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Débito e crédito em colunas separadas'),
          value: split,
          onChanged: (value) {
            if (value) {
              onChanged(
                mapping.copyWith(
                  clearAmount: true,
                  debitColumn: mapping.amountColumn,
                ),
              );
            } else {
              onChanged(
                mapping.copyWith(
                  amountColumn:
                      mapping.debitColumn ??
                      mapping.creditColumn ??
                      table.columnCount - 1,
                  clearDebit: true,
                  clearCredit: true,
                ),
              );
            }
          },
        ),
        if (!split)
          DropdownButtonFormField<int?>(
            key: ValueKey('amount-${mapping.amountColumn}'),
            initialValue: mapping.amountColumn,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Valor'),
            items: _columnItems(),
            onChanged: (value) {
              if (value != null) {
                onChanged(mapping.copyWith(amountColumn: value));
              }
            },
          )
        else ...[
          DropdownButtonFormField<int?>(
            key: ValueKey('debit-${mapping.debitColumn}'),
            initialValue: mapping.debitColumn,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Débito (saídas)'),
            items: _columnItems(optional: true),
            onChanged: (value) => onChanged(
              value == null
                  ? mapping.copyWith(clearDebit: true)
                  : mapping.copyWith(debitColumn: value),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: ValueKey('credit-${mapping.creditColumn}'),
            initialValue: mapping.creditColumn,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Crédito (entradas)'),
            items: _columnItems(optional: true),
            onChanged: (value) => onChanged(
              value == null
                  ? mapping.copyWith(clearCredit: true)
                  : mapping.copyWith(creditColumn: value),
            ),
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('decimal-${mapping.decimalSeparator}'),
          initialValue: mapping.decimalSeparator,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Separador decimal'),
          items: const [
            DropdownMenuItem(value: ',', child: Text('Vírgula (1.234,56)')),
            DropdownMenuItem(value: '.', child: Text('Ponto (1,234.56)')),
          ],
          onChanged: (value) {
            if (value != null) {
              onChanged(mapping.copyWith(decimalSeparator: value));
            }
          },
        ),
        if (!split)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Valores positivos são despesas'),
            subtitle: const Text('Comum em CSV de fatura de cartão'),
            value: mapping.invertSign,
            onChanged: (value) =>
                onChanged(mapping.copyWith(invertSign: value)),
          ),
      ],
    );
  }
}
