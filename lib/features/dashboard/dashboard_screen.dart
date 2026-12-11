import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/providers/user_profile_provider.dart';
import 'package:bestfin/core/providers/sidebar_provider.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/widgets/page_info_modal.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/presentation/widgets/quick_transaction_sheet.dart';

import 'package:bestfin/features/dashboard/domain/dashboard_greeting.dart';
import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_sync_indicator_provider.dart';
import 'package:bestfin/features/dashboard/presentation/providers/home_widgets_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/home_widgets_edit_sheet.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/balance_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_grid.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_header.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_home_widget.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_load_states.dart';
import 'package:bestfin/features/onboarding/presentation/providers/tutorial_provider.dart';
import 'package:bestfin/features/onboarding/presentation/widgets/tutorial_runner.dart';
import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  final _customizeKey = GlobalKey(debugLabel: 'tutorial_customize');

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
        .animate(autoPlay: !_entrancePlayed, value: _entrancePlayed ? 1 : null)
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
    final syncErrorMessage = ref.watch(
      syncStateProvider.select((s) => s.backgroundErrorMessage),
    );
    // Troca de período: os dados anteriores continuam na tela e só este
    // indicador discreto (no header fixo) sinaliza a recarga.
    final isReloading = ref.watch(
      dashboardProvider.select((async) => async.isReloading && async.hasValue),
    );
    final syncIndicator = ref.watch(dashboardSyncIndicatorProvider);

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
                delegate: DashboardHeaderDelegate(
                  cs: cs,
                  tt: tt,
                  greeting: dashboardGreeting(
                    hour: DateTime.now().hour,
                    firstName: profile.firstName,
                  ),
                  profile: profile,
                  hidden: hidden,
                  syncIndicator: syncIndicator,
                  isReloading: isReloading,
                  topInset: MediaQuery.paddingOf(context).top,
                  customizeKey: _customizeKey,
                  showHeaderIcon:
                      !Breakpoints.isExpanded(context) ||
                      ref.watch(sidebarCollapsedProvider),
                  onToggleHidden: () =>
                      ref.read(valuesHiddenProvider.notifier).toggle(),
                  onCustomize: () => showHomeWidgetsEditSheet(context),
                  onShowInfo: () => _showDashboardInfo(context),
                  onSyncErrorTap: syncErrorMessage == null
                      ? null
                      : () => _showSyncErrorDialog(context, syncErrorMessage),
                ),
              ),
              // O Consumer devolve um sliver: no layout compacto a lista de
              // widgets é lazy (SliverList); no médio/expandido o DashboardGrid
              // precisa medir todos os filhos e segue num box adapter.
              Consumer(
                builder: (context, ref, child) {
                  final dashboardAsync = ref.watch(dashboardProvider);
                  // Lido uma única vez aqui e passado adiante —
                  // DashboardHomeWidget é construído em loop e não deve
                  // observar providers.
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
                      );
                    },
                    loading: () =>
                        const SliverToBoxAdapter(child: DashboardSkeleton()),
                    error: (err, stack) => SliverToBoxAdapter(
                      child: DashboardError(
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
  }) {
    if (Breakpoints.isCompact(context)) {
      return _buildCompactLayout(data, periodIndex, visibleWidgets);
    }
    return SliverToBoxAdapter(
      child: _buildMediumLayout(data, periodIndex, visibleWidgets),
    );
  }

  /// Layout compacto: uma coluna lazy — só os cards próximos da área visível
  /// são construídos (os gráficos do fim da página não custam nada até o
  /// usuário rolar até eles).
  Widget _buildCompactLayout(
    DashboardData data,
    int periodIndex,
    List<HomeWidgetId> visibleWidgets,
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
                DashboardHomeWidget(
                  id: visibleWidgets[i],
                  data: data,
                  periodIndex: periodIndex,
                ),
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
                  DashboardHomeWidget(
                    id: visibleWidgets[i],
                    data: data,
                    periodIndex: periodIndex,
                  ),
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
      description:
          'Acompanhe suas finanças de forma rápida com widgets configuráveis. Veja saldo total, receitas e despesas do período, extrato recente, gráficos e muito mais em uma única tela.',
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
}
