import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/providers/user_profile_provider.dart';
import 'package:bestfin/core/providers/sidebar_provider.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/core/theme/typography.dart';
import 'package:bestfin/core/utils/error_details.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/widgets/animated_chip.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/core/widgets/skeleton.dart';
import 'package:bestfin/core/widgets/profile_avatar.dart';
import 'package:bestfin/core/widgets/page_info_modal.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/pending_deletion_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/quick_transaction_sheet.dart';
import 'package:bestfin/features/transactions/presentation/widgets/transaction_tile.dart';
import 'package:bestfin/features/transactions/presentation/widgets/delete_transaction_sheet.dart';

import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:bestfin/features/dashboard/presentation/providers/shortcuts_provider.dart';
import 'package:bestfin/features/dashboard/presentation/providers/home_widgets_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/shortcuts_edit_sheet.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/home_widgets_edit_sheet.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/balance_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/free_to_spend_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/spending_donut.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/income_expense_bar.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/upcoming_bills.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/goals_progress.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/insight_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/chart_semantics.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/chart_widgets_wrapper.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_grid.dart';
import 'package:bestfin/features/gamification/presentation/widgets/streaks_dashboard_widget.dart';
import 'package:bestfin/features/budgets/presentation/widgets/budgets_overview_card.dart';
import 'package:bestfin/features/cashflow/presentation/widgets/cashflow_projection_card.dart';
import 'package:bestfin/features/onboarding/presentation/providers/tutorial_provider.dart';
import 'package:bestfin/features/onboarding/presentation/widgets/tutorial_runner.dart';
import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  static const _filters = ['Este mês', 'Semana', '3 meses', '6 meses', 'Ano'];

  final _customizeKey = GlobalKey(debugLabel: 'tutorial_customize');

  static String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Bom dia';
    if (hour < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  /// Demonstração prática do primeiro passo do tutorial: abre o fluxo real de
  /// nova transação (despesa) e retorna quando o modal é fechado.
  Future<void> _runTransactionDemo() {
    return showAdaptiveModal<void>(
      context: context,
      maxHeightFraction: 0.95,
      builder: (_) =>
          const QuickTransactionSheet(initialType: TransactionType.expense),
    );
  }

  /// As animações de entrada dos cards tocam só na primeira exibição. Com a
  /// lista lazy, um card que sai e volta para a tela é recriado; sem esta
  /// trava ele repetiria o fade/slide a cada rolagem.
  bool _entrancePlayed = false;
  Timer? _entranceTimer;

  void _scheduleEntranceEnd() {
    if (_entrancePlayed || _entranceTimer != null) return;
    _entranceTimer = Timer(const Duration(milliseconds: 1500), () {
      _entrancePlayed = true;
    });
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    super.dispose();
  }

  Widget _entrance(Widget child, {required Duration delay}) {
    return child
        .animate(
          autoPlay: !_entrancePlayed,
          value: _entrancePlayed ? 1 : null,
        )
        .fadeIn(duration: 400.ms, delay: delay)
        .slideY(begin: 0.1, end: 0, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final visibleWidgets = ref.watch(homeWidgetsProvider);
    final hidden = ref.watch(valuesHiddenProvider);
    final tutorialKeys = ref.watch(tutorialKeysProvider);
    final profile = ref.watch(userProfileProvider);
    final syncState = ref.watch(syncStateProvider);
    // Troca de período: os dados anteriores continuam na tela e só este
    // indicador discreto (no header fixo) sinaliza a recarga.
    final isReloading = ref.watch(
      dashboardProvider.select((async) => async.isReloading && async.hasValue),
    );
    final isSyncingBg =
        syncState.status == SyncStatus.syncing && syncState.isBackground;
    final syncIndicator = isSyncingBg
        ? _SyncIndicator.syncing
        : syncState.backgroundJustSucceeded
        ? _SyncIndicator.success
        : syncState.backgroundErrorMessage != null
        ? _SyncIndicator.error
        : _SyncIndicator.none;

    return TutorialRunner(
      fabKey: tutorialKeys.fabKey,
      transactionsTabKey: tutorialKeys.transactionsTabKey,
      reportsTabKey: tutorialKeys.reportsTabKey,
      maisTabKey: tutorialKeys.maisTabKey,
      customizeKey: _customizeKey,
      onCreateTransaction: _runTransactionDemo,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(dashboardProvider);
            await ref.read(dashboardProvider.future);
          },
          color: cs.primary,
          backgroundColor: cs.surfaceContainerHighest,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _DashboardHeaderDelegate(
                  cs: cs,
                  tt: tt,
                  greeting: profile.firstName != null
                      ? '${_getGreeting()}, ${profile.firstName}'
                      : _getGreeting(),
                  profile: profile,
                  hidden: hidden,
                  syncIndicator: syncIndicator,
                  isReloading: isReloading,
                  customizeKey: _customizeKey,
                  showHeaderIcon:
                      !Breakpoints.isExpanded(context) ||
                      ref.watch(sidebarCollapsedProvider),
                  onToggleHidden: () =>
                      ref.read(valuesHiddenProvider.notifier).toggle(),
                  onCustomize: () => showHomeWidgetsEditSheet(context),
                  onShowInfo: () => _showDashboardInfo(context),
                  onSyncErrorTap: syncState.backgroundErrorMessage == null
                      ? null
                      : () => _showSyncErrorDialog(
                          context,
                          syncState.backgroundErrorMessage!,
                        ),
                ),
              ),
              // O Consumer devolve um sliver: no layout compacto a lista de
              // widgets é lazy (SliverList); no médio/expandido o DashboardGrid
              // precisa medir todos os filhos e segue num box adapter.
              Consumer(
                builder: (context, ref, child) {
                  final dashboardAsync = ref.watch(dashboardProvider);
                  // Lido uma única vez aqui e passado adiante — _buildWidget
                  // roda em loop e não deve observar providers.
                  final periodIndex = ref.watch(dashboardPeriodProvider);

                  return dashboardAsync.when(
                    // Ao trocar o período o provider recarrega; em vez do
                    // spinner em tela cheia mantemos os dados anteriores.
                    skipLoadingOnReload: true,
                    data: (data) {
                      _scheduleEntranceEnd();
                      return _buildResponsiveContent(
                        data: data,
                        periodIndex: periodIndex,
                        visibleWidgets: visibleWidgets,
                        cs: cs,
                        tt: tt,
                      );
                    },
                    loading: () => const SliverToBoxAdapter(
                      child: _DashboardSkeleton(),
                    ),
                    error: (err, stack) => SliverToBoxAdapter(
                      child: _DashboardError(
                        error: err,
                        stackTrace: stack,
                        onRetry: () => ref.invalidate(dashboardProvider),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Devolve um sliver com o conteúdo do dashboard.
  Widget _buildResponsiveContent({
    required DashboardData data,
    required int periodIndex,
    required List<HomeWidgetId> visibleWidgets,
    required ColorScheme cs,
    required TextTheme tt,
  }) {
    if (Breakpoints.isCompact(context)) {
      return _buildCompactLayout(data, periodIndex, visibleWidgets, cs, tt);
    }
    return SliverToBoxAdapter(
      child: _buildMediumLayout(data, periodIndex, visibleWidgets, cs, tt),
    );
  }

  /// Layout compacto: uma coluna lazy — só os cards próximos da área visível
  /// são construídos (os gráficos do fim da página não custam nada até o
  /// usuário rolar até eles).
  Widget _buildCompactLayout(
    DashboardData data,
    int periodIndex,
    List<HomeWidgetId> visibleWidgets,
    ColorScheme cs,
    TextTheme tt,
  ) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      sliver: SliverList.builder(
        itemCount: visibleWidgets.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Align(
              alignment: AlignmentDirectional.topStart,
              child: _entrance(
                BalanceCard(
                  balanceInCents: data.totalBalance,
                  monthlyIncome: data.monthlyIncome,
                  monthlyExpense: data.monthlyExpense,
                ),
                delay: 100.ms,
              ),
            );
          }
          final i = index - 1;
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: _entrance(
                _buildWidget(visibleWidgets[i], data, periodIndex, cs, tt),
                delay: Duration(milliseconds: 150 + i * 50),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMediumLayout(
    DashboardData data,
    int periodIndex,
    List<HomeWidgetId> visibleWidgets,
    ColorScheme cs,
    TextTheme tt,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _entrance(
            BalanceCard(
              balanceInCents: data.totalBalance,
              monthlyIncome: data.monthlyIncome,
              monthlyExpense: data.monthlyExpense,
            ),
            delay: 100.ms,
          ),
          const SizedBox(height: 16),
          DashboardGrid(
            children: [
              for (int i = 0; i < visibleWidgets.length; i++)
                _entrance(
                  _buildWidget(visibleWidgets[i], data, periodIndex, cs, tt),
                  delay: Duration(milliseconds: 150 + i * 50),
                ),
            ],
          ),
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  void _showDashboardInfo(BuildContext context) {
    showPageInfoModal(
      context: context,
      title: 'BestFin',
      description: 'Acompanhe suas finanças de forma rápida com widgets configuráveis. Veja saldo total, receitas e despesas do período, extrato recente, gráficos e muito mais em uma única tela.',
      features: [
        'Widgets configuráveis (arraste e personalize)',
        'Saldo total e valor livre para gastar',
        'Gráfico de despesas por categoria',
        'Receitas e despesas do período',
        'Metas, orçamentos e projeção de caixa',
        'Transações recentes e contas a pagar',
      ],
    );
  }

  void _showSyncErrorDialog(BuildContext context, String message) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Erro ao sincronizar'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              context.push('/sync');
            },
            child: const Text('Ver sincronização'),
          ),
        ],
      ),
    );
  }

  /// Gráfico do dashboard: camada de pintura própria (animações/hover do
  /// gráfico não repintam os vizinhos) e resumo textual para leitores de tela.
  Widget _chart({required String summary, required Widget child}) {
    return RepaintBoundary(
      child: Semantics(container: true, label: summary, child: child),
    );
  }

  Widget _buildWidget(
    HomeWidgetId id,
    DashboardData data,
    int periodIndex,
    ColorScheme cs,
    TextTheme tt,
  ) {
    final widget = switch (id) {
      HomeWidgetId.freeToSpend => FreeToSpendCard(
        amountInCents: data.freeToSpendAmount,
        percentage: data.freeToSpendPercentage,
      ),
      HomeWidgetId.incomeExpenseBar => _chart(
        summary: incomeExpenseSummary(
          income: data.monthlyIncome,
          expense: data.monthlyExpense,
          periodLabel: _filters[periodIndex],
        ),
        child: IncomeExpenseBar(
          monthlyIncome: data.monthlyIncome,
          monthlyExpense: data.monthlyExpense,
          periodLabel: _filters[periodIndex],
        ),
      ),
      HomeWidgetId.spendingDonut => _chart(
        summary: spendingDonutSummary(data.categoryExpenses),
        child: SpendingDonut(categoryExpenses: data.categoryExpenses),
      ),
      HomeWidgetId.goalsProgress => GoalsProgress(goals: data.activeGoals),
      HomeWidgetId.upcomingBills => UpcomingBills(
        transactions: data.upcomingTransactions,
      ),
      HomeWidgetId.streaks => const StreaksDashboardWidget(),
      HomeWidgetId.insightCard => const InsightCard(),
      HomeWidgetId.monthlyBarChart => _chart(
        summary: monthlyHistorySummary(data.monthlyHistory),
        child: MonthlyBarChartWidgetWrapper(bars: data.monthlyHistory),
      ),
      HomeWidgetId.netWorthLineChart => _chart(
        summary: netWorthSummary(data.netWorthHistory),
        child: NetWorthLineChartWidgetWrapper(points: data.netWorthHistory),
      ),
      HomeWidgetId.categoryRanking => _chart(
        summary: categoryRankingSummary(data.categoryRanking),
        child: CategoryRankingWidgetWrapper(items: data.categoryRanking),
      ),
      HomeWidgetId.cashFlowLineChart => _chart(
        summary: cashFlowSummary(data.cashFlowHistory),
        child: CashFlowLineChartWidgetWrapper(points: data.cashFlowHistory),
      ),
      HomeWidgetId.periodFilter => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _SectionHeader(title: 'Período', cs: cs, tt: tt),
            const SizedBox(height: 12),
            _QuickActionsRow(
              selectedIndex: periodIndex,
              onSelect: (i) =>
                  ref.read(dashboardPeriodProvider.notifier).select(i),
              filters: _filters,
            ),
          ],
        ),
      ),
      HomeWidgetId.quickActions => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _SectionHeader(
              title: 'Ações rápidas',
              actionLabel: 'Editar',
              onAction: () {
                showAdaptiveModal(
                  context: context,
                  builder: (context) => const ShortcutsEditSheet(),
                );
              },
              cs: cs,
              tt: tt,
            ),
            const SizedBox(height: 12),
            const _ShortcutsRow(),
          ],
        ),
      ),
      HomeWidgetId.recentTransactions => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _SectionHeader(
              title: 'Últimas transações',
              actionLabel: 'Ver todas',
              onAction: () => context.go('/transactions'),
              cs: cs,
              tt: tt,
            ),
            const SizedBox(height: 8),
            _RecentTransactionsList(transactions: data.recentTransactions),
          ],
        ),
      ),
      HomeWidgetId.budgetsOverview => const BudgetsOverviewCard(),
      HomeWidgetId.cashFlowProjection => const CashFlowProjectionCard(),
    };

    return widget;
  }
}

enum _SyncIndicator { none, syncing, success, error }

/// Placeholder do carregamento inicial do dashboard — ocupa o lugar do saldo
/// e dos primeiros cards em vez de um spinner central.
class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: SkeletonGroup(
        semanticsLabel: 'Carregando seu resumo financeiro',
        child: Column(
          children: [
            SkeletonCard(height: 180),
            SizedBox(height: 12),
            SkeletonCard(height: 96),
            SizedBox(height: 12),
            SkeletonCard(height: 220),
            SizedBox(height: 12),
            SkeletonCard(height: 160),
          ],
        ),
      ),
    );
  }
}

/// Estado de erro do dashboard: mensagem amigável, "Tentar Novamente" e um
/// bloco expansível com o detalhe técnico (sem caminhos de arquivo/banco),
/// que pode ser copiado para um relato de problema.
class _DashboardError extends StatelessWidget {
  const _DashboardError({
    required this.error,
    required this.onRetry,
    this.stackTrace,
  });

  final Object error;
  final StackTrace? stackTrace;
  final VoidCallback onRetry;

  Future<void> _copy(BuildContext context, String details) async {
    await Clipboard.setData(ClipboardData(text: details));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Detalhes copiados.')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final details = describeErrorForUser(error, stackTrace: stackTrace);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: cs.error),
            const SizedBox(height: 16),
            Text(
              'Erro ao carregar os dados do Dashboard.',
              textAlign: TextAlign.center,
              style: tt.titleMedium?.copyWith(color: cs.error),
            ),
            const SizedBox(height: 8),
            Text(
              'Não foi possível carregar os dados. Tente novamente.',
              textAlign: TextAlign.center,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              child: const Text('Tentar Novamente'),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Material(
                color: cs.surfaceContainerLow,
                borderRadius: context.shapes.button,
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(
                    Icons.bug_report_outlined,
                    color: cs.onSurfaceVariant,
                  ),
                  title: Text('Detalhes técnicos', style: tt.titleSmall),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      details,
                      style: AppTypography.monospace.copyWith(
                        fontSize: tt.bodySmall?.fontSize,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () => _copy(context, details),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copiar detalhes'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _DashboardHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _DashboardHeaderDelegate({
    required this.cs,
    required this.tt,
    required this.greeting,
    required this.profile,
    required this.hidden,
    required this.syncIndicator,
    required this.isReloading,
    required this.onToggleHidden,
    required this.onCustomize,
    required this.onShowInfo,
    required this.showHeaderIcon,
    this.onSyncErrorTap,
    this.customizeKey,
  });

  final ColorScheme cs;
  final TextTheme tt;
  final String greeting;
  final UserProfile profile;
  final bool hidden;
  final _SyncIndicator syncIndicator;

  /// Dados sendo recarregados com os anteriores ainda na tela (troca de
  /// período): mostra uma barra de progresso fina no lugar do divisor.
  final bool isReloading;
  final VoidCallback onToggleHidden;
  final VoidCallback onCustomize;
  final VoidCallback onShowInfo;
  final VoidCallback? onSyncErrorTap;
  final GlobalKey? customizeKey;
  final bool showHeaderIcon;

  @override
  double get maxExtent => 96.0;

  @override
  double get minExtent => 56.0;

  @override
  bool shouldRebuild(_DashboardHeaderDelegate old) =>
      old.greeting != greeting ||
      old.profile.photoPath != profile.photoPath ||
      old.hidden != hidden ||
      old.showHeaderIcon != showHeaderIcon ||
      old.syncIndicator != syncIndicator ||
      old.isReloading != isReloading ||
      old.cs != cs ||
      old.showHeaderIcon != showHeaderIcon;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final subtitleOpacity = (1.0 - t / 0.7).clamp(0.0, 1.0);
    final showDivider = t > 0.5;

    return Material(
      color: cs.surface,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // A foto do usuário substitui o ícone do app e
                            // aparece mesmo quando a sidebar já mostra a
                            // marca (showHeaderIcon false) — é identidade do
                            // usuário, não branding.
                            if (profile.hasPhoto) ...[
                              ProfileAvatar(profile: profile, radius: 14),
                              const SizedBox(width: 8),
                            ] else if (showHeaderIcon) ...[
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [cs.primary, cs.secondary],
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              'BestFin',
                              style: TextStyle.lerp(
                                tt.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                                tt.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                                t,
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                              child: switch (syncIndicator) {
                                _SyncIndicator.syncing => Padding(
                                  key: const ValueKey('syncing'),
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Semantics(
                                    label: 'Sincronizando',
                                    child:
                                        Icon(
                                              Icons.sync_rounded,
                                              size: 14,
                                              color: cs.primary.withValues(
                                                alpha: 0.7,
                                              ),
                                            )
                                            .animate(onPlay: (c) => c.repeat())
                                            .rotate(duration: 1200.ms),
                                  ),
                                ),
                                _SyncIndicator.success => Padding(
                                  key: const ValueKey('success'),
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Icon(
                                    Icons.check_circle_outline_rounded,
                                    size: 14,
                                    color: cs.primary,
                                    semanticLabel: 'Sincronizado',
                                  ),
                                ),
                                _SyncIndicator.error => Padding(
                                  key: const ValueKey('error'),
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Tooltip(
                                    message: 'Erro ao sincronizar — ver detalhes',
                                    child: InkWell(
                                      onTap: onSyncErrorTap,
                                      customBorder: const CircleBorder(),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.error_outline_rounded,
                                          size: 14,
                                          color: cs.error,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                _SyncIndicator.none => const SizedBox.shrink(
                                  key: ValueKey('idle'),
                                ),
                              },
                            ),
                          ],
                        ),
                        if (subtitleOpacity > 0.01)
                          Opacity(
                            opacity: subtitleOpacity,
                            child: Text(
                              greeting,
                              style: tt.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TonalIconButton(
                    icon: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Icon(
                        hidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        key: ValueKey(hidden),
                        size: 18,
                      ),
                    ),
                    tooltip: hidden ? 'Mostrar valores' : 'Ocultar valores',
                    onPressed: onToggleHidden,
                    cs: cs,
                  ),
                  const SizedBox(width: 6),
                  _TonalIconButton(
                    icon: const Icon(Icons.info_outline_rounded, size: 18),
                    tooltip: 'Sobre esta tela',
                    onPressed: onShowInfo,
                    cs: cs,
                  ),
                  const SizedBox(width: 6),
                  _TonalIconButton(
                    key: customizeKey,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    tooltip: 'Personalizar página inicial',
                    onPressed: onCustomize,
                    cs: cs,
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 2,
            child: isReloading
                ? Semantics(
                    label: 'Atualizando dados do período',
                    liveRegion: true,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: cs.primary,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  )
                : AnimatedOpacity(
                    duration: const Duration(milliseconds: 100),
                    opacity: showDivider ? 1.0 : 0.0,
                    child: Divider(
                      height: 2,
                      thickness: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TonalIconButton extends StatelessWidget {
  const _TonalIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.cs,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final radius = context.shapes.chip;
    // Botão só-ícone: o Tooltip cuida do hover/long-press e o Semantics dá
    // papel de botão + rótulo ao leitor de tela (sem duplicar o texto).
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: radius,
            ),
            child: Center(child: ExcludeSemantics(child: icon)),
          ),
        ),
      ),
    );
  }
}

class _ShortcutsRow extends ConsumerWidget {
  const _ShortcutsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final shortcutsAsync = ref.watch(shortcutsProvider);

    return shortcutsAsync.when(
      data: (shortcuts) {
        if (shortcuts.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: shortcuts.map((shortcut) {
              final color = shortcut.getColor(cs);
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: () => context.push(shortcut.route),
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                shortcut.icon,
                                size: 20,
                                color: color,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              shortcut.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
      loading: () => const Center(child: AppLoadingIndicator()),
      error: (e, s) => const SizedBox.shrink(),
    );
  }
}

/// Lista de "Últimas transações" da Home. Reaproveita o mesmo [TransactionTile]
/// da tela de Transações para manter a listagem visualmente consistente
/// (ícone de categoria, entidade, badges de pendente/agendada e ações de
/// duplicar/excluir/marcar como pago), diferindo apenas por não ter modo de
/// seleção em massa.
class _RecentTransactionsList extends ConsumerWidget {
  const _RecentTransactionsList({required this.transactions});

  final List<TransactionModel> transactions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    // Transações com exclusão pendente ("Desfazer") somem na hora.
    final pendingDeletion = ref.watch(pendingTransactionDeletionProvider);
    final transactions = pendingDeletion.isEmpty
        ? this.transactions
        : [
            for (final tx in this.transactions)
              if (!pendingDeletion.contains(tx.id)) tx,
          ];

    if (transactions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
        child: Center(
          child: Text(
            'Nenhuma transação recente encontrada.',
            style: tt.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final tx in transactions)
          TransactionTile(
            transaction: tx,
            onTap: () {
              if (Breakpoints.isCompact(context)) {
                context.push('/transaction/edit', extra: tx);
              } else {
                ref
                    .read(transactionFormModalProvider.notifier)
                    .open(transaction: tx);
              }
            },
            onClone: () {
              if (Breakpoints.isCompact(context)) {
                context.push('/transaction/new?isCloning=true', extra: tx);
              } else {
                ref
                    .read(transactionFormModalProvider.notifier)
                    .open(transaction: tx, isCloning: true);
              }
            },
            onDelete: () => showDeleteTransactionSheet(
              context,
              ref,
              tx,
              allowUndo: true,
            ),
            onMarkAsPaid: tx.isPending
                ? () => ref.read(markTransactionAsPaidProvider)(tx.id)
                : null,
          ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.cs,
    required this.tt,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final ColorScheme cs;
  final TextTheme tt;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Container(
              width: 2,
              height: 18,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: tt.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (actionLabel != null) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: onAction,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionLabel!,
                        style: tt.labelMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: cs.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickActionsRow extends StatelessWidget {
  const _QuickActionsRow({
    required this.selectedIndex,
    required this.onSelect,
    required this.filters,
  });

  final int selectedIndex;
  final void Function(int) onSelect;
  final List<String> filters;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: filters.length,
        separatorBuilder: (context, i) => const SizedBox(width: 8),
        itemBuilder: (context, i) => AnimatedChip(
          label: filters[i],
          selected: selectedIndex == i,
          onTap: () => onSelect(i),
          delay: Duration(milliseconds: 200 + i.clamp(0, 4) * 60),
        ),
      ),
    );
  }
}
