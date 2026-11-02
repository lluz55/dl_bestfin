import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/notifications/priority_reminder_provider.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/widgets/account_selector.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/category_multi_select_button.dart';
import 'package:bestfin/core/widgets/icon_color_picker_button.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/presentation/providers/priorities_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/amount_input.dart';

class PriorityFormScreen extends ConsumerStatefulWidget {
  const PriorityFormScreen({super.key, this.existingPriority});

  final PriorityModel? existingPriority;

  @override
  ConsumerState<PriorityFormScreen> createState() => _PriorityFormScreenState();
}

class _PriorityFormScreenState extends ConsumerState<PriorityFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _notesController = TextEditingController();

  bool _hasMin = false;
  bool _hasMax = false;
  int _minInCents = 0;
  int _maxInCents = 0;
  PriorityHorizon _horizon = PriorityHorizon.medium;
  bool _horizonTouched = false;
  int _priority = 3;
  DateTime? _targetDate;
  String? _accountId;
  String _color = '#1E88E5';
  String _icon = 'shopping_bag';
  int _leadTimeMinutes = -1; // -1 = usar padrão global
  List<String> _categoryIds = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.existingPriority;
    if (p != null) {
      _nameController.text = p.name;
      _notesController.text = p.notes ?? '';
      _hasMin = p.estimatedMinInCents != null;
      _hasMax = p.estimatedMaxInCents != null;
      _minInCents = p.estimatedMinInCents ?? 0;
      _maxInCents = p.estimatedMaxInCents ?? 0;
      _horizon = p.horizon;
      _horizonTouched = true;
      _priority = p.priority;
      _targetDate = p.targetDate;
      _accountId = p.accountId;
      _color = p.color ?? '#1E88E5';
      _icon = p.icon ?? 'shopping_bag';
      _leadTimeMinutes = p.reminderLeadTimeMinutes ?? -1;
      _categoryIds = List<String>.from(p.categoryIds);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickTargetDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: widget.existingPriority == null
          ? DateTime.now()
          : DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      _targetDate = picked;
      if (!_horizonTouched) {
        _horizon = PriorityModel.suggestHorizon(picked);
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final min = _hasMin ? _minInCents : null;
    final max = _hasMax ? _maxInCents : null;
    if (min != null && max != null && min > max) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('O valor mínimo não pode ser maior que o máximo.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(priorityRepositoryProvider);

    try {
      final id = widget.existingPriority?.id;
      if (id == null) {
        final newId = await repo.createPriority(
          name: _nameController.text.trim(),
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          estimatedMinInCents: min,
          estimatedMaxInCents: max,
          horizon: _horizon,
          priority: _priority,
          targetDate: _targetDate,
          accountId: _accountId,
          color: _color,
          icon: _icon,
          reminderLeadTimeMinutes: _leadTimeMinutes < 0
              ? null
              : _leadTimeMinutes,
          categoryIds: _categoryIds,
        );
        await _scheduleReminder(newId);
        if (!mounted) return;
        context.pop();
      } else {
        await repo.updatePriority(
          id: id,
          name: _nameController.text.trim(),
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          estimatedMinInCents: min,
          estimatedMaxInCents: max,
          horizon: _horizon,
          priority: _priority,
          targetDate: _targetDate,
          accountId: _accountId,
          color: _color,
          icon: _icon,
          reminderLeadTimeMinutes: _leadTimeMinutes < 0
              ? null
              : _leadTimeMinutes,
          categoryIds: _categoryIds,
        );
        await _scheduleReminder(id);
        if (!mounted) return;
        context.pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Erro ao salvar: $e')));
    }
  }

  /// Agenda o lembrete sem deixar uma falha de SO/plugin derrubar o save já
  /// persistido (o usuário veria "Erro ao salvar" e poderia duplicar o item).
  Future<void> _scheduleReminder(String id) async {
    try {
      await ref.read(priorityReminderSchedulerProvider).scheduleOne(id);
    } catch (e) {
      debugPrint('Falha ao agendar lembrete da prioridade $id: $e');
    }
  }

  List<DropdownMenuItem<int>> _leadTimeItems() {
    const fixedValues = {-1, 0, 1440, 2880, 4320, 10080};
    final items = <DropdownMenuItem<int>>[
      const DropdownMenuItem(value: -1, child: Text('Padrão do app')),
      const DropdownMenuItem(value: 0, child: Text('No dia')),
      const DropdownMenuItem(value: 1440, child: Text('1 dia antes')),
      const DropdownMenuItem(value: 2880, child: Text('2 dias antes')),
      const DropdownMenuItem(value: 4320, child: Text('3 dias antes')),
      const DropdownMenuItem(value: 10080, child: Text('1 semana antes')),
    ];
    // Valor vindo de sync/backup fora dos presets: preserva a opção em vez de
    // disparar o assert de "exactly one item with value" no dropdown.
    if (!fixedValues.contains(_leadTimeMinutes)) {
      items.add(
        DropdownMenuItem(
          value: _leadTimeMinutes,
          child: Text(_leadTimeLabel(_leadTimeMinutes)),
        ),
      );
    }
    return items;
  }

  String _leadTimeLabel(int minutes) {
    if (minutes == 0) return 'No dia';
    if (minutes % 10080 == 0) {
      final weeks = minutes ~/ 10080;
      return weeks == 1 ? '1 semana antes' : '$weeks semanas antes';
    }
    final days = minutes ~/ 1440;
    return days == 1 ? '1 dia antes' : '$days dias antes';
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final categories =
        ref
            .watch(allFlatCategoriesProvider)
            .where((c) => !c.isArchived)
            .toList()
          ..sort((a, b) => a.displayName.compareTo(b.displayName));

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppPageAppBar(
        title: widget.existingPriority == null
            ? 'Nova prioridade'
            : 'Editar prioridade',
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nome da compra *',
                hintText: 'Ex: Notebook novo',
                prefixIcon: const Icon(Icons.shopping_bag_outlined),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Informe um nome' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _notesController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Observações (opcional)',
                prefixIcon: const Icon(Icons.notes_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Valor estimado',
              style: tt.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Faixa opcional — usada para ordenar e pré-preencher a compra.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            _AmountField(
              label: 'Valor mínimo',
              enabled: _hasMin,
              amountInCents: _minInCents,
              onToggle: (v) => setState(() => _hasMin = v),
              onChanged: (v) => setState(() => _minInCents = v),
            ),
            const SizedBox(height: 10),
            _AmountField(
              label: 'Valor máximo',
              enabled: _hasMax,
              amountInCents: _maxInCents,
              onToggle: (v) => setState(() => _hasMax = v),
              onChanged: (v) => setState(() => _maxInCents = v),
            ),
            const SizedBox(height: 20),
            Text(
              'Horizonte',
              style: tt.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<PriorityHorizon>(
              segments: const [
                ButtonSegment(
                  value: PriorityHorizon.short,
                  label: Text('Curto'),
                  icon: Icon(Icons.flash_on_rounded),
                ),
                ButtonSegment(
                  value: PriorityHorizon.medium,
                  label: Text('Médio'),
                  icon: Icon(Icons.timelapse_rounded),
                ),
                ButtonSegment(
                  value: PriorityHorizon.long,
                  label: Text('Longo'),
                  icon: Icon(Icons.landscape_rounded),
                ),
              ],
              selected: {_horizon},
              onSelectionChanged: (selection) {
                setState(() {
                  _horizon = selection.first;
                  _horizonTouched = true;
                });
              },
              showSelectedIcon: false,
            ),
            const SizedBox(height: 20),
            Text(
              'Prioridade',
              style: tt.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var level = 1; level <= 5; level++)
                  ChoiceChip(
                    label: Text('$level'),
                    selected: _priority == level,
                    onSelected: (_) => setState(() => _priority = level),
                  ),
              ],
            ),
            Text(
              '1 = mais alta',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            _DateField(
              label: 'Data estimada',
              date: _targetDate,
              icon: Icons.event_rounded,
              placeholder: 'Sem data definida',
              onTap: _pickTargetDate,
              onClear: _targetDate != null
                  ? () => setState(() => _targetDate = null)
                  : null,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              initialValue: _leadTimeMinutes,
              decoration: InputDecoration(
                labelText: 'Lembrete',
                prefixIcon: const Icon(Icons.notifications_active_outlined),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              items: _leadTimeItems(),
              onChanged: (v) {
                if (v != null) setState(() => _leadTimeMinutes = v);
              },
            ),
            const SizedBox(height: 14),
            AccountSelector(
              selectedAccountId: _accountId,
              hint: 'Conta prevista (opcional)',
              showBalance: false,
              onAccountSelected: (account) {
                setState(() => _accountId = account?.id);
              },
            ),
            const SizedBox(height: 14),
            if (categories.isNotEmpty)
              CategoryMultiSelectButton(
                selectedIds: _categoryIds,
                onChanged: (ids) => setState(() => _categoryIds = ids),
                candidates: categories,
                label: 'Categorias',
              ),
            const SizedBox(height: 14),
            IconColorPickerButton(
              selectedIcon: _icon,
              selectedColorHex: _color,
              label: 'Ícone e cor',
              onChanged: (icon, color) {
                setState(() {
                  _icon = icon;
                  _color = color;
                });
              },
            ),
            const SizedBox(height: 28),
            AppButton(
              label: 'Salvar',
              expanded: true,
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.label,
    required this.enabled,
    required this.amountInCents,
    required this.onToggle,
    required this.onChanged,
  });

  final String label;
  final bool enabled;
  final int amountInCents;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: enabled
              ? AmountInput(
                  amountInCents: amountInCents,
                  label: label,
                  onChanged: onChanged,
                )
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: context.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '$label: sem valor',
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        const SizedBox(width: 8),
        Switch.adaptive(value: enabled, onChanged: onToggle),
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.icon,
    required this.placeholder,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? date;
  final IconData icon;
  final String placeholder;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          suffixIcon: onClear == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Limpar',
                  onPressed: onClear,
                ),
        ),
        child: Text(
          date == null ? placeholder : DateFormatter.formatDate(date!),
          style: date == null ? TextStyle(color: cs.onSurfaceVariant) : null,
        ),
      ),
    );
  }
}
