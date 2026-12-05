import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/utils/icon_mapper.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/section_header.dart';
import 'package:bestfin/features/accounts/domain/models/account.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/credit_cards/domain/models/credit_card.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_cards_provider.dart';
import 'package:bestfin/features/search/domain/usecases/search_matcher.dart';
import 'package:bestfin/features/search/presentation/providers/global_search_provider.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Busca global: transações, contas, cartões, categorias e telas/atalhos do
/// app, navegando direto para o resultado. Aberta por `/search` (Ctrl+K no
/// desktop).
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});

  /// Quantas instâncias estão montadas — usado pelo atalho Ctrl+K para não
  /// empilhar a busca sobre ela mesma.
  static int _openCount = 0;

  static bool get isOpen => _openCount > 0;

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  static const _debounceDuration = Duration(milliseconds: 300);

  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void initState() {
    super.initState();
    GlobalSearchScreen._openCount++;
  }

  @override
  void dispose() {
    GlobalSearchScreen._openCount--;
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(_debounceDuration, () {
      if (!mounted) return;
      setState(() => _query = value.trim());
    });
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  void _openDestination(SearchDestination destination) {
    if (destination.isTab) {
      context.go(destination.route);
    } else {
      context.pushReplacement(destination.route);
    }
  }

  void _openTransaction(TransactionModel tx) {
    final groupId = tx.groupId;
    if (groupId != null) {
      context.pushReplacement('/transaction/group/$groupId');
      return;
    }
    if (Breakpoints.isCompact(context)) {
      context.pushReplacement('/transaction/edit', extra: tx);
    } else {
      // Em telas largas o formulário é o painel modal do shell principal.
      // Vai para a aba de transações (desfazendo qualquer rota empilhada,
      // que esconderia o painel) e abre o modal por cima dela.
      final notifier = ref.read(transactionFormModalProvider.notifier);
      context.go('/transactions');
      notifier.open(transaction: tx);
    }
  }

  void _searchInTransactionList() {
    final notifier = ref.read(transactionFiltersProvider.notifier);
    notifier.update((state) => state.copyWith(query: _query));
    context.go('/transactions');
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final query = _query;
    final hasQuery = query.isNotEmpty;

    final destinations = rankByPrefix(
      query,
      kSearchDestinations.where(
        (d) => searchMatches(query, [d.label, ...d.keywords]),
      ),
      (d) => d.label,
    );
    final accounts = hasQuery
        ? rankByPrefix(
            query,
            ref
                .watch(activeAccountsProvider)
                .where((a) => searchMatches(query, [a.name, a.type.label])),
            (a) => a.name,
          )
        : const <Account>[];
    final cards = hasQuery
        ? rankByPrefix(
            query,
            (ref.watch(creditCardsStreamProvider).value ??
                    const <CreditCardModel>[])
                .where((c) => !c.isArchived && searchMatches(query, [c.name])),
            (c) => c.name,
          )
        : const <CreditCardModel>[];
    final categories = hasQuery
        ? rankByPrefix(
            query,
            ref
                .watch(allFlatCategoriesProvider)
                .where(
                  (c) =>
                      !c.isArchived &&
                      searchMatches(query, [c.displayName, c.description]),
                ),
            (c) => c.name,
          )
        : const <CategoryModel>[];
    final transactionsAsync = hasQuery
        ? ref.watch(globalSearchTransactionsProvider(query))
        : const AsyncData(<TransactionModel>[]);
    final transactions = transactionsAsync.value ?? const <TransactionModel>[];

    final nothingFound =
        hasQuery &&
        !transactionsAsync.isLoading &&
        destinations.isEmpty &&
        accounts.isEmpty &&
        cards.isEmpty &&
        categories.isEmpty &&
        transactions.isEmpty;

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(
          backgroundColor: cs.surface,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Fechar busca',
            onPressed: _close,
          ),
          titleSpacing: 0,
          title: TextField(
            controller: _controller,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Buscar transações, contas, categorias, telas…',
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
            ),
          ),
          actions: [
            if (_controller.text.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Limpar busca',
                onPressed: () {
                  _debounce?.cancel();
                  _controller.clear();
                  setState(() => _query = '');
                },
              ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, thickness: 0.5),
          ),
        ),
        body: nothingFound
            ? const EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Nada encontrado',
                description:
                    'Tente outro termo: descrição, favorecido, categoria, '
                    'valor (ex.: 45,90) ou o nome de uma tela.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                children: [
                  if (transactions.isNotEmpty) ...[
                    const SectionHeader(title: 'Transações', isFirst: true),
                    for (final tx in transactions)
                      _TransactionResultTile(
                        transaction: tx,
                        onTap: () => _openTransaction(tx),
                      ),
                    ListTile(
                      leading: const Icon(Icons.manage_search_rounded),
                      title: Text('Ver "$query" na lista de transações'),
                      subtitle:
                          transactions.length >= kGlobalSearchTransactionLimit
                          ? const Text(
                              'Mostrando as $kGlobalSearchTransactionLimit '
                              'mais recentes',
                            )
                          : null,
                      onTap: _searchInTransactionList,
                    ),
                  ],
                  if (accounts.isNotEmpty) ...[
                    const SectionHeader(title: 'Contas'),
                    for (final account in accounts)
                      ListTile(
                        leading: Icon(
                          IconMapper.fromCodePoint(
                            int.tryParse(account.icon) ?? 0,
                          ),
                        ),
                        title: Text(account.name),
                        subtitle: Text(account.type.label),
                        onTap: () =>
                            context.pushReplacement('/accounts/${account.id}'),
                      ),
                  ],
                  if (cards.isNotEmpty) ...[
                    const SectionHeader(title: 'Cartões'),
                    for (final card in cards)
                      ListTile(
                        leading: const Icon(Icons.credit_card_rounded),
                        title: Text(card.name),
                        onTap: () =>
                            context.pushReplacement('/credit-cards/${card.id}'),
                      ),
                  ],
                  if (categories.isNotEmpty) ...[
                    const SectionHeader(title: 'Categorias'),
                    for (final category in categories)
                      ListTile(
                        leading: Icon(
                          category.iconData,
                          color: category.parsedColor,
                        ),
                        title: Text(category.displayName),
                        subtitle: Text(
                          category.type == 'income' ? 'Receita' : 'Despesa',
                        ),
                        onTap: () {
                          // Filtra a lista de transações pela categoria.
                          ref.read(transactionFiltersProvider.notifier).state =
                              TransactionFilters(categoryId: category.id);
                          context.go('/transactions');
                        },
                      ),
                  ],
                  if (destinations.isNotEmpty) ...[
                    SectionHeader(title: 'Telas e atalhos', isFirst: !hasQuery),
                    for (final destination in destinations)
                      ListTile(
                        leading: Icon(destination.icon),
                        title: Text(destination.label),
                        onTap: () => _openDestination(destination),
                      ),
                  ],
                  if (transactionsAsync.isLoading)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _TransactionResultTile extends StatelessWidget {
  const _TransactionResultTile({
    required this.transaction,
    required this.onTap,
  });

  final TransactionModel transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final colors = context.customColors;
    final tx = transaction;
    final amountColor = switch (tx.type) {
      TransactionType.income => colors.income,
      TransactionType.expense => colors.expense,
      TransactionType.transfer => colors.transfer,
    };
    final details = [
      DateFormatter.formatDate(tx.date),
      if (tx.category != null) tx.category!.displayName,
      if (tx.entity != null) tx.entity!.name,
    ].join(' · ');

    return ListTile(
      leading: Icon(
        tx.category?.iconData ?? Icons.receipt_long_outlined,
        color: tx.category?.parsedColor ?? cs.onSurfaceVariant,
      ),
      title: Text(tx.description, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        CurrencyFormatter.formatCents(tx.amount),
        style: context.textTheme.labelLarge?.copyWith(color: amountColor),
      ),
      onTap: onTap,
    );
  }
}
