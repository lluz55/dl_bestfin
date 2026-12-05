import 'package:flutter/material.dart';

import 'package:bestfin/features/budgets/presentation/widgets/budgets_overview_card.dart';
import 'package:bestfin/features/cashflow/presentation/widgets/cashflow_projection_card.dart';
import 'package:bestfin/features/dashboard/domain/dashboard_greeting.dart';
import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/dashboard/presentation/providers/home_widgets_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/chart_semantics.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/chart_widgets_wrapper.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_period_section.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_recent_transactions.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_shortcuts_section.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/free_to_spend_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/goals_progress.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/income_expense_bar.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/insight_card.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/spending_donut.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/upcoming_bills.dart';
import 'package:bestfin/features/gamification/presentation/widgets/streaks_dashboard_widget.dart';

/// Um card configurável da Home ([HomeWidgetId]) montado a partir dos dados
/// já carregados do dashboard.
///
/// Não observa providers: é construído em loop pela lista/grid do dashboard,
/// que lê [periodIndex] uma única vez e repassa.
class DashboardHomeWidget extends StatelessWidget {
  const DashboardHomeWidget({
    super.key,
    required this.id,
    required this.data,
    required this.periodIndex,
  });

  final HomeWidgetId id;
  final DashboardData data;
  final int periodIndex;

  @override
  Widget build(BuildContext context) {
    final periodLabel = kDashboardPeriodLabels[periodIndex];
    return switch (id) {
      HomeWidgetId.freeToSpend => FreeToSpendCard(
        amountInCents: data.freeToSpendAmount,
        percentage: data.freeToSpendPercentage,
      ),
      HomeWidgetId.incomeExpenseBar => _DashboardChart(
        summary: incomeExpenseSummary(
          income: data.monthlyIncome,
          expense: data.monthlyExpense,
          periodLabel: periodLabel,
        ),
        child: IncomeExpenseBar(
          monthlyIncome: data.monthlyIncome,
          monthlyExpense: data.monthlyExpense,
          periodLabel: periodLabel,
        ),
      ),
      HomeWidgetId.spendingDonut => _DashboardChart(
        summary: spendingDonutSummary(data.categoryExpenses),
        child: SpendingDonut(categoryExpenses: data.categoryExpenses),
      ),
      HomeWidgetId.goalsProgress => GoalsProgress(goals: data.activeGoals),
      HomeWidgetId.upcomingBills => UpcomingBills(
        transactions: data.upcomingTransactions,
      ),
      HomeWidgetId.streaks => const StreaksDashboardWidget(),
      HomeWidgetId.insightCard => const InsightCard(),
      HomeWidgetId.monthlyBarChart => _DashboardChart(
        summary: monthlyHistorySummary(data.monthlyHistory),
        child: MonthlyBarChartWidgetWrapper(bars: data.monthlyHistory),
      ),
      HomeWidgetId.netWorthLineChart => _DashboardChart(
        summary: netWorthSummary(data.netWorthHistory),
        child: NetWorthLineChartWidgetWrapper(points: data.netWorthHistory),
      ),
      HomeWidgetId.categoryRanking => _DashboardChart(
        summary: categoryRankingSummary(data.categoryRanking),
        child: CategoryRankingWidgetWrapper(items: data.categoryRanking),
      ),
      HomeWidgetId.cashFlowLineChart => _DashboardChart(
        summary: cashFlowSummary(data.cashFlowHistory),
        child: CashFlowLineChartWidgetWrapper(points: data.cashFlowHistory),
      ),
      HomeWidgetId.periodFilter => DashboardPeriodSection(
        selectedIndex: periodIndex,
      ),
      HomeWidgetId.quickActions => const DashboardShortcutsSection(),
      HomeWidgetId.recentTransactions => DashboardRecentTransactionsSection(
        transactions: data.recentTransactions,
      ),
      HomeWidgetId.budgetsOverview => const BudgetsOverviewCard(),
      HomeWidgetId.cashFlowProjection => const CashFlowProjectionCard(),
    };
  }
}

/// Gráfico do dashboard: camada de pintura própria (animações/hover do
/// gráfico não repintam os vizinhos) e resumo textual para leitores de tela.
class _DashboardChart extends StatelessWidget {
  const _DashboardChart({required this.summary, required this.child});

  final String summary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Semantics(container: true, label: summary, child: child),
    );
  }
}
