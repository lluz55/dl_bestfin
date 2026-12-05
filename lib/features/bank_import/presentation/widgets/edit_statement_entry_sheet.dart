import 'package:flutter/material.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/transactions/presentation/widgets/amount_input.dart';

/// Edição de descrição, data e valor de uma linha da revisão do extrato.
///
/// [onSave] recebe o lançamento editado e devolve a mensagem de erro quando
/// ele é inválido — a folha continua aberta mostrando o erro — ou `null`,
/// quando a folha fecha.
class EditStatementEntrySheet extends StatefulWidget {
  const EditStatementEntrySheet({
    super.key,
    required this.entry,
    required this.onSave,
  });

  final BankStatementEntry entry;
  final String? Function(BankStatementEntry edited) onSave;

  @override
  State<EditStatementEntrySheet> createState() =>
      _EditStatementEntrySheetState();
}

class _EditStatementEntrySheetState extends State<EditStatementEntrySheet> {
  late final TextEditingController _description = TextEditingController(
    text: widget.entry.description,
  );
  late DateTime _date = widget.entry.date;
  late int _amountCents = widget.entry.amountCents;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: kBankImportMinDate,
      lastDate: bankImportMaxDate(DateTime.now()),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  Future<void> _editAmount() async {
    final picked = await showAdaptiveModal<int>(
      context: context,
      builder: (_) => AmountKeypadSheet(initialAmountInCents: _amountCents),
    );
    if (picked == null || !mounted) return;
    setState(() => _amountCents = picked);
  }

  void _save() {
    final error = widget.onSave(
      widget.entry.copyWith(
        description: _description.text,
        date: _date,
        amountCents: _amountCents,
      ),
    );
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final error = _error;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Editar lançamento', style: tt.titleLarge),
          const SizedBox(height: 16),
          TextField(
            key: const Key('edit-entry-description'),
            controller: _description,
            maxLength: kBankImportMaxDescriptionLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Descrição'),
          ),
          const SizedBox(height: 8),
          ListTile(
            key: const Key('edit-entry-date'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_rounded),
            title: const Text('Data'),
            subtitle: Text(DateFormatter.formatDate(_date)),
            onTap: _pickDate,
          ),
          ListTile(
            key: const Key('edit-entry-amount'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.payments_rounded),
            title: const Text('Valor'),
            subtitle: Text(
              CurrencyFormatter.formatCents(
                _amountCents,
                ignoreVisibility: true,
              ),
            ),
            onTap: _editAmount,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: tt.bodyMedium?.copyWith(color: cs.error),
              ),
            ),
          const SizedBox(height: 16),
          AppButton(
            key: const Key('edit-entry-save'),
            label: 'Salvar',
            icon: Icons.check_rounded,
            expanded: true,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
