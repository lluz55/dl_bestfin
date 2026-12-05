import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/shell/nav_shortcut.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Tela ou atalho do app alcançável pela busca global.
class SearchDestination {
  const SearchDestination({
    required this.label,
    required this.icon,
    required this.route,
    this.keywords = const [],
    this.isTab = false,
  });

  final String label;
  final IconData icon;
  final String route;

  /// Sinônimos que também levam a este destino.
  final List<String> keywords;

  /// Aba principal do shell — abre com `go` em vez de `push`.
  final bool isTab;
}

/// Sinônimos por rota para os destinos vindos de [NavShortcut].
const Map<String, List<String>> _shortcutKeywords = {
  '/accounts': ['banco', 'carteira', 'saldo'],
  '/categories': ['categoria', 'subcategoria'],
  '/credit-cards': ['cartão', 'crédito', 'fatura'],
  '/recurring': ['recorrência', 'assinatura', 'repetir'],
  '/budgets': ['orçamento', 'limite', 'envelope'],
  '/cashflow': ['fluxo de caixa', 'previsão'],
  '/goals': ['meta', 'objetivo'],
  '/investments': ['investimento', 'carteira', 'ações'],
  '/financing': ['financiamento', 'empréstimo', 'parcelas'],
  '/gamification': ['badges', 'sequência', 'streak'],
  '/transactions/pending': ['pendentes', 'confirmar', 'fila'],
  '/pdf-import': ['extrato', 'comprovante', 'ocr', 'foto'],
  '/sync': ['sincronização', 'nostr', 'dispositivos'],
  '/sync/household': ['família', 'grupo', 'compartilhar'],
  '/backup': ['backup', 'exportar', 'restaurar', 'csv', 'json'],
};

/// Catálogo de telas/atalhos pesquisáveis. As abas e as telas sem atalho de
/// barra lateral são declaradas aqui; o restante vem de [NavShortcut] para
/// não duplicar rótulos, ícones e rotas.
final List<SearchDestination> kSearchDestinations = [
  const SearchDestination(
    label: 'Início',
    icon: Icons.home_rounded,
    route: '/home',
    keywords: ['dashboard', 'resumo', 'home'],
    isTab: true,
  ),
  const SearchDestination(
    label: 'Transações',
    icon: Icons.swap_horiz_rounded,
    route: '/transactions',
    keywords: ['lançamentos', 'extrato', 'gastos'],
    isTab: true,
  ),
  const SearchDestination(
    label: 'Relatórios',
    icon: Icons.bar_chart_rounded,
    route: '/reports',
    keywords: ['gráficos', 'análise', 'sankey'],
    isTab: true,
  ),
  const SearchDestination(
    label: 'Mais',
    icon: Icons.grid_view_rounded,
    route: '/more',
    keywords: ['menu'],
    isTab: true,
  ),
  const SearchDestination(
    label: 'Nova transação',
    icon: Icons.add_rounded,
    route: '/transaction/new',
    keywords: ['adicionar', 'lançar', 'despesa', 'receita', 'criar'],
  ),
  const SearchDestination(
    label: 'Inserir várias transações',
    icon: Icons.playlist_add_rounded,
    route: '/transaction/bulk-new',
    keywords: ['em massa', 'lote', 'bulk'],
  ),
  for (final shortcut in NavShortcut.values)
    SearchDestination(
      label: shortcut.label,
      icon: shortcut.icon,
      route: shortcut.route,
      keywords: _shortcutKeywords[shortcut.route] ?? const [],
    ),
  const SearchDestination(
    label: 'Importar extrato (OFX/CSV)',
    icon: Icons.upload_file_rounded,
    route: '/bank-import',
    keywords: ['ofx', 'csv', 'banco', 'extrato', 'importação'],
  ),
  const SearchDestination(
    label: 'Regras de categorização',
    icon: Icons.rule_rounded,
    route: '/categorization-rules',
    keywords: ['regra', 'categorizar', 'automático'],
  ),
  const SearchDestination(
    label: 'Parcelamentos',
    icon: Icons.calendar_view_month_rounded,
    route: '/installments',
    keywords: ['parcelas', 'parcelado'],
  ),
  const SearchDestination(
    label: 'Assinaturas',
    icon: Icons.subscriptions_outlined,
    route: '/recurring/subscriptions',
    keywords: ['streaming', 'mensalidade'],
  ),
  const SearchDestination(
    label: 'Configurações',
    icon: Icons.settings_outlined,
    route: '/settings',
    keywords: ['tema', 'segurança', 'pin', 'biometria', 'preferências'],
  ),
];

/// Máximo de transações exibidas na busca global.
const int kGlobalSearchTransactionLimit = 30;

/// Transações que casam com o texto (descrição, notas, favorecido, categoria
/// e valor), mais recentes primeiro. autoDispose: a chave é o texto digitado.
final globalSearchTransactionsProvider = FutureProvider.autoDispose
    .family<List<TransactionModel>, String>((ref, query) async {
      final text = query.trim();
      if (text.length < 2) return const [];
      final repository = ref.watch(transactionRepositoryProvider);
      final all = await repository
          .watchTransactionsWithFilters(searchText: text)
          .first;
      return all.take(kGlobalSearchTransactionLimit).toList();
    });
