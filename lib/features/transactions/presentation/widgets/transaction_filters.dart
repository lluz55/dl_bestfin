import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/animated_chip.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/core/utils/icon_mapper.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_cards_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/period_calendar_picker.dart';

class TransactionFiltersWidget extends ConsumerWidget {
  const TransactionFiltersWidget({super.key});

  void _showTypeFilter(BuildContext context, WidgetRef ref) {
    final filters = ref.read(transactionFiltersProvider);

    showAdaptiveModal<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Filtrar por Tipo',
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: const Text('Todos'),
                  leading: const Icon(Icons.all_inclusive),
                  selected: filters.type == null,
                  onTap: () {
                    ref
                        .read(transactionFiltersProvider.notifier)
                        .update((state) => state.copyWith(clearType: true));
                    Navigator.of(context).pop();
                  },
                ),
                for (var type in TransactionType.values)
                  ListTile(
                    title: Text(type.label),
                    leading: Icon(
                      type == TransactionType.income
                          ? Icons.arrow_downward
                          : type == TransactionType.expense
                          ? Icons.arrow_upward
                          : Icons.swap_horiz,
                    ),
                    selected: filters.type == type.name,
                    onTap: () {
                      ref
                          .read(transactionFiltersProvider.notifier)
                          .update((state) => state.copyWith(type: type.name));
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAccountFilter(BuildContext context, WidgetRef ref) {
    final activeAccounts = ref.read(activeAccountsProvider);

    showAdaptiveModal<void>(
      context: context,
      builder: (context) {
        return Consumer(
          builder: (context, ref, child) {
            final currentFilters = ref.watch(transactionFiltersProvider);
            final selectedIds = currentFilters.accountIds;
            final accountIdSet = activeAccounts.map((a) => a.id).toSet();

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Filtrar Contas',
                        style: context.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          ref.read(transactionFiltersProvider.notifier).update((
                            state,
                          ) {
                            final updated = state.accountIds
                                .where((id) => !accountIdSet.contains(id))
                                .toList();
                            return state.copyWith(accountIds: updated);
                          });
                        },
                        child: const Text('Limpar'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView(
                      children: [
                        for (var account in activeAccounts)
                          _AccountFilterTile(
                            name: account.name,
                            icon: IconMapper.fromCodePoint(
                              int.parse(account.icon),
                            ),
                            color: Color(
                              int.parse(
                                'FF${account.color.replaceFirst('#', '')}',
                                radix: 16,
                              ),
                            ),
                            isSelected: selectedIds.contains(account.id),
                            onTap: () => _toggleAccount(ref, account.id),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'APLICAR',
                    expanded: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCreditCardFilter(BuildContext context, WidgetRef ref) {
    final creditCards = ref.read(creditCardsStreamProvider).value ?? [];

    showAdaptiveModal<void>(
      context: context,
      builder: (context) {
        return Consumer(
          builder: (context, ref, child) {
            final currentFilters = ref.watch(transactionFiltersProvider);
            final selectedIds = currentFilters.creditCardIds;
            final cardIdSet = creditCards.map((c) => c.id).toSet();

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Filtrar Cartões',
                        style: context.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          ref.read(transactionFiltersProvider.notifier).update((
                            state,
                          ) {
                            final updated = state.creditCardIds
                                .where((id) => !cardIdSet.contains(id))
                                .toList();
                            return state.copyWith(creditCardIds: updated);
                          });
                        },
                        child: const Text('Limpar'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView(
                      children: [
                        for (var card in creditCards)
                          _AccountFilterTile(
                            name: card.name,
                            icon: Icons.credit_card_rounded,
                            color: Color(
                              int.parse(
                                'FF${(card.color ?? "#2196F3").replaceFirst('#', '')}',
                                radix: 16,
                              ),
                            ),
                            isSelected: selectedIds.contains(card.id),
                            onTap: () => _toggleCreditCard(ref, card.id),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'APLICAR',
                    expanded: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _toggleAccount(WidgetRef ref, String id) {
    ref.read(transactionFiltersProvider.notifier).update((state) {
      final current = List<String>.from(state.accountIds);
      if (current.contains(id)) {
        current.remove(id);
      } else {
        current.add(id);
      }
      return state.copyWith(accountIds: current);
    });
  }

  void _toggleCreditCard(WidgetRef ref, String id) {
    ref.read(transactionFiltersProvider.notifier).update((state) {
      final current = List<String>.from(state.creditCardIds);
      if (current.contains(id)) {
        current.remove(id);
      } else {
        current.add(id);
      }
      return state.copyWith(creditCardIds: current);
    });
  }

  void _showCategoryFilter(BuildContext context, WidgetRef ref) {
    final filters = ref.read(transactionFiltersProvider);
    final categories = ref.read(allFlatCategoriesProvider);

    showAdaptiveModal<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Filtrar por Categoria',
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        title: const Text('Todas as Categorias'),
                        leading: const Icon(Icons.category_outlined),
                        selected: filters.categoryId == null,
                        onTap: () {
                          ref
                              .read(transactionFiltersProvider.notifier)
                              .update(
                                (state) => state.copyWith(clearCategory: true),
                              );
                          Navigator.of(context).pop();
                        },
                      ),
                      for (var category in categories)
                        ListTile(
                          title: Text(category.displayName),
                          leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: category.parsedColor.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              category.iconData,
                              color: category.parsedColor,
                            ),
                          ),
                          selected: filters.categoryId == category.id,
                          onTap: () {
                            ref
                                .read(transactionFiltersProvider.notifier)
                                .update(
                                  (state) =>
                                      state.copyWith(categoryId: category.id),
                                );
                            Navigator.of(context).pop();
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showDateFilter(BuildContext context, WidgetRef ref) async {
    await PeriodCalendarPicker.show(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(transactionFiltersProvider);
    final accounts = ref.watch(activeAccountsProvider);
    final creditCards = ref.watch(creditCardsStreamProvider).value ?? [];
    final categories = ref.watch(allFlatCategoriesProvider);

    String typeLabel = 'Tipo';
    if (filters.type != null) {
      typeLabel = TransactionType.fromString(filters.type!).label;
    }

    final selectedAccountIds = filters.accountIds
        .where((id) => accounts.any((a) => a.id == id))
        .toList();
    String accountLabel = 'Contas';
    if (selectedAccountIds.length == 1) {
      final acc = accounts
          .where((a) => a.id == selectedAccountIds.first)
          .firstOrNull;
      accountLabel = acc?.name ?? '1 Conta';
    } else if (selectedAccountIds.length > 1) {
      accountLabel = '${selectedAccountIds.length} Contas';
    }

    final selectedCardIds = filters.creditCardIds
        .where((id) => creditCards.any((c) => c.id == id))
        .toList();
    String cardLabel = 'Cartões';
    if (selectedCardIds.length == 1) {
      final card = creditCards
          .where((c) => c.id == selectedCardIds.first)
          .firstOrNull;
      cardLabel = card?.name ?? '1 Cartão';
    } else if (selectedCardIds.length > 1) {
      cardLabel = '${selectedCardIds.length} Cartões';
    }

    String categoryLabel = 'Categoria';
    if (filters.categoryId != null) {
      // A categoria pode vir de um filtro restaurado/salvo antes de a lista
      // carregar (ou já ter sido excluída): nunca assumir que existe.
      final cat = categories
          .where((c) => c.id == filters.categoryId)
          .firstOrNull;
      categoryLabel = cat?.displayName ?? 'Categoria';
    }

    String dateLabel = 'Período';
    if (filters.startDate != null && filters.endDate != null) {
      dateLabel =
          '${DateFormatter.formatDate(filters.startDate!)} - ${DateFormatter.formatDate(filters.endDate!)}';
    }

    final savedCount =
        ref.watch(savedTransactionFiltersProvider).value?.length ?? 0;

    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          if (filters.hasQuery) ...[
            InputChip(
              avatar: const Icon(Icons.search_rounded, size: 16),
              label: Text(
                '"${filters.query.trim()}"',
                overflow: TextOverflow.ellipsis,
              ),
              onDeleted: () {
                ref
                    .read(transactionFiltersProvider.notifier)
                    .update((state) => state.copyWith(clearQuery: true));
              },
              deleteButtonTooltipMessage: 'Limpar busca',
            ),
            const SizedBox(width: 8),
          ],
          AnimatedChip(
            label: savedCount > 0 ? 'Salvos ($savedCount)' : 'Salvos',
            icon: Icons.bookmark_border_rounded,
            onTap: () => _showSavedFilters(context, ref),
          ),
          const SizedBox(width: 8),
          AnimatedChip(
            label: typeLabel,
            icon: Icons.filter_alt_outlined,
            selected: filters.type != null,
            onTap: () => _showTypeFilter(context, ref),
          ),
          if (accounts.isNotEmpty) ...[
            const SizedBox(width: 8),
            AnimatedChip(
              label: accountLabel,
              icon: Icons.account_balance_outlined,
              selected: selectedAccountIds.isNotEmpty,
              onTap: () => _showAccountFilter(context, ref),
              delay: const Duration(milliseconds: 50),
            ),
          ],
          if (creditCards.isNotEmpty) ...[
            const SizedBox(width: 8),
            AnimatedChip(
              label: cardLabel,
              icon: Icons.credit_card_outlined,
              selected: selectedCardIds.isNotEmpty,
              onTap: () => _showCreditCardFilter(context, ref),
              delay: const Duration(milliseconds: 100),
            ),
          ],
          const SizedBox(width: 8),
          AnimatedChip(
            label: categoryLabel,
            icon: Icons.category_outlined,
            selected: filters.categoryId != null,
            onTap: () => _showCategoryFilter(context, ref),
            delay: const Duration(milliseconds: 150),
          ),
          const SizedBox(width: 8),
          AnimatedChip(
            label: dateLabel,
            icon: Icons.calendar_month_outlined,
            selected: filters.startDate != null,
            onTap: () => _showDateFilter(context, ref),
            delay: const Duration(milliseconds: 200),
          ),
          if (!filters.isEmpty) ...[
            const SizedBox(width: 12),
            IconButton(
              icon: const Icon(Icons.clear_all),
              tooltip: 'Limpar filtros',
              onPressed: () {
                ref.read(transactionFiltersProvider.notifier).state =
                    const TransactionFilters();
              },
            ),
          ],
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const _TransactionSearchField(), chips],
    );
  }

  void _showSavedFilters(BuildContext context, WidgetRef ref) {
    showAdaptiveModal<void>(
      context: context,
      builder: (_) => const _SavedFiltersSheet(),
    );
  }
}

/// Campo de busca textual da lista: descrição, notas, favorecido, categoria e
/// valor. Aplica o filtro com debounce para não refazer a consulta a cada
/// tecla.
class _TransactionSearchField extends ConsumerStatefulWidget {
  const _TransactionSearchField();

  @override
  ConsumerState<_TransactionSearchField> createState() =>
      _TransactionSearchFieldState();
}

class _TransactionSearchFieldState
    extends ConsumerState<_TransactionSearchField> {
  static const _debounceDuration = Duration(milliseconds: 300);

  late final TextEditingController _controller;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: ref.read(transactionFiltersProvider).query,
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    // Rebuild imediato só para mostrar/ocultar o botão de limpar.
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(_debounceDuration, () => _apply(value));
  }

  void _apply(String value) {
    if (!mounted) return;
    final query = value.trim();
    if (query == ref.read(transactionFiltersProvider).query) return;
    ref
        .read(transactionFiltersProvider.notifier)
        .update((state) => state.copyWith(query: query));
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() {});
    _apply('');
  }

  @override
  Widget build(BuildContext context) {
    // Mantém o campo em sincronia quando o texto muda por fora (chip de busca
    // removido, "Limpar filtros", navegação vinda do dashboard).
    ref.listen(transactionFiltersProvider.select((f) => f.query), (_, next) {
      if (next != _controller.text.trim()) {
        _debounce?.cancel();
        _controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
        setState(() {});
      }
    });

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: TextField(
        controller: _controller,
        onChanged: _onChanged,
        onSubmitted: (value) {
          _debounce?.cancel();
          _apply(value);
        },
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Buscar por descrição, favorecido, categoria ou valor',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Limpar busca',
                  onPressed: _clear,
                ),
        ),
      ),
    );
  }
}

/// Filtros salvos: aplicar, excluir e salvar o conjunto atual com um nome.
class _SavedFiltersSheet extends ConsumerStatefulWidget {
  const _SavedFiltersSheet();

  @override
  ConsumerState<_SavedFiltersSheet> createState() => _SavedFiltersSheetState();
}

class _SavedFiltersSheetState extends ConsumerState<_SavedFiltersSheet> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveCurrent() async {
    final filters = ref.read(transactionFiltersProvider);
    final saved = await ref
        .read(savedTransactionFiltersProvider.notifier)
        .save(_nameController.text, filters);
    if (!mounted) return;
    if (saved) {
      _nameController.clear();
      FocusScope.of(context).unfocus();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível salvar: informe um nome (limite de 30 filtros).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(transactionFiltersProvider);
    final saved =
        ref.watch(savedTransactionFiltersProvider).value ??
        const <SavedTransactionFilter>[];
    final canSave = !current.isEmptyIgnoringQuery;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Filtros salvos',
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            if (saved.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Nenhum filtro salvo. Aplique filtros na lista e salve o '
                  'conjunto com um nome para reutilizar depois.',
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in saved)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.bookmark_rounded),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          tooltip: 'Excluir filtro salvo',
                          onPressed: () => ref
                              .read(savedTransactionFiltersProvider.notifier)
                              .delete(item.id),
                        ),
                        onTap: () {
                          // Mantém o texto de busca atual; troca o resto.
                          ref.read(transactionFiltersProvider.notifier).state =
                              item.filters.copyWith(query: current.query);
                          Navigator.of(context).pop();
                        },
                      ),
                  ],
                ),
              ),
            const Divider(height: 24),
            TextField(
              controller: _nameController,
              enabled: canSave,
              maxLength: 40,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saveCurrent(),
              decoration: InputDecoration(
                labelText: 'Nome do filtro',
                helperText: canSave
                    ? 'Salva tipo, contas, cartões, categoria e período atuais.'
                    : 'Aplique algum filtro na lista para poder salvar.',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'SALVAR FILTROS ATUAIS',
              icon: Icons.bookmark_add_outlined,
              expanded: true,
              onPressed: canSave ? _saveCurrent : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountFilterTile extends StatelessWidget {
  final String name;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _AccountFilterTile({
    required this.name,
    required this.icon,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        name,
        style: context.textTheme.bodyLarge?.copyWith(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      trailing: Checkbox(
        value: isSelected,
        onChanged: (_) => onTap(),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      onTap: onTap,
    );
  }
}
