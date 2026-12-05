import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/animated_card.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/dashboard/domain/insight_nlg_service.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_insights_provider.dart';
import 'package:bestfin/features/dashboard/presentation/utils/category_navigation.dart';
import 'package:bestfin/features/gamification/domain/models/financial_insight.dart';
import 'package:bestfin/features/gamification/presentation/providers/gamification_providers.dart';

/// Card de insights do dashboard.
///
/// Mostra até [maxDashboardInsights] insights reais calculados pelo
/// [InsightNlgService] (via [dashboardInsightsProvider]). Quando a lista vem
/// vazia — ou enquanto ela carrega — mantém o comportamento anterior: exibe a
/// primeira dica de gamificação. Se também não houver dica, o card não aparece.
class InsightCard extends ConsumerWidget {
  const InsightCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights =
        ref.watch(dashboardInsightsProvider).value ??
        const <DashboardInsight>[];

    if (insights.isNotEmpty) {
      return _DashboardInsightsCard(insights: insights);
    }

    return const _GamificationInsightCard();
  }
}

// ── Insights reais (tarefa 83, itens D + E) ─────────────────────────────────

class _DashboardInsightsCard extends ConsumerWidget {
  const _DashboardInsightsCard({required this.insights});

  final List<DashboardInsight> insights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;

    return AnimatedCard(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: cs.primary, size: 18),
              const SizedBox(width: 8),
              Text(
                'INSIGHTS',
                style: tt.labelSmall?.copyWith(
                  color: cs.primary,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < insights.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            _InsightTile(
              insight: insights[i],
              onTap: () => _navigate(context, ref, insights[i].route),
            ),
          ],
        ],
      ),
    );
  }

  void _navigate(BuildContext context, WidgetRef ref, InsightRoute route) {
    switch (route.type) {
      case InsightRouteType.category:
        final categoryId = route.targetId;
        if (categoryId == null || categoryId.isEmpty) {
          context.go('/transactions');
        } else {
          goToTransactionsForCategory(context, ref, categoryId);
        }
      case InsightRouteType.budget:
        context.push('/budgets');
      case InsightRouteType.recurringList:
        context.push('/recurring');
      case InsightRouteType.dashboard:
        // Já estamos no dashboard; nada a fazer.
        break;
    }
  }
}

class _InsightTile extends StatelessWidget {
  const _InsightTile({required this.insight, required this.onTap});

  final DashboardInsight insight;
  final VoidCallback onTap;

  IconData get _icon {
    switch (insight.kind) {
      case DashboardInsightKind.anomaly:
        return Icons.warning_amber_rounded;
      case DashboardInsightKind.budget:
        return Icons.pie_chart_outline;
      case DashboardInsightKind.recurrence:
        return Icons.autorenew_rounded;
      case DashboardInsightKind.summary:
        return Icons.insights_rounded;
    }
  }

  String get _label {
    switch (insight.kind) {
      case DashboardInsightKind.anomaly:
        return 'FORA DO PADRÃO';
      case DashboardInsightKind.budget:
        return 'ORÇAMENTO';
      case DashboardInsightKind.recurrence:
        return 'RECORRÊNCIA';
      case DashboardInsightKind.summary:
        return 'RESUMO';
    }
  }

  Color _color(BuildContext context) {
    final cs = context.colorScheme;
    switch (insight.severity) {
      case InsightSeverity.critical:
        return cs.error;
      case InsightSeverity.warning:
        return context.customColors.warning;
      case InsightSeverity.info:
        return cs.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final color = _color(context);
    final canNavigate = insight.route.type != InsightRouteType.dashboard;

    return InkWell(
      onTap: canNavigate ? onTap : null,
      borderRadius: context.shapes.button,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: context.shapes.button,
              ),
              child: Icon(_icon, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _label,
                    style: tt.labelSmall?.copyWith(
                      color: color,
                      letterSpacing: 1.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    CurrencyFormatter.sanitizeText(insight.text),
                    style: tt.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            if (canNavigate) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Dicas de gamificação (fallback preservado) ──────────────────────────────

class _GamificationInsightCard extends ConsumerWidget {
  const _GamificationInsightCard();

  Color _categoryColor(InsightCategory? category, ColorScheme cs) {
    switch (category) {
      case InsightCategory.debt:
        return cs.error;
      case InsightCategory.savings:
        return cs.primary;
      case InsightCategory.budget:
        return cs.tertiary;
      case InsightCategory.cashflow:
        return cs.secondary;
      case InsightCategory.investment:
        return cs.primary;
      case InsightCategory.creditCard:
        return cs.tertiary;
      case InsightCategory.subscription:
        return cs.secondary;
      case InsightCategory.goal:
        return cs.primary;
      case InsightCategory.behavior:
        return cs.secondary;
      default:
        return cs.primary;
    }
  }

  String _categoryTitle(InsightCategory? category) {
    switch (category) {
      case InsightCategory.debt:
        return 'Dívidas';
      case InsightCategory.savings:
        return 'Economia';
      case InsightCategory.budget:
        return 'Orçamento';
      case InsightCategory.cashflow:
        return 'Fluxo';
      case InsightCategory.investment:
        return 'Investimentos';
      case InsightCategory.creditCard:
        return 'Cartão';
      case InsightCategory.subscription:
        return 'Assinaturas';
      case InsightCategory.goal:
        return 'Metas';
      case InsightCategory.behavior:
        return 'Comportamento';
      default:
        return 'Dica';
    }
  }

  IconData _categoryIcon(InsightCategory? category) {
    switch (category) {
      case InsightCategory.debt:
        return Icons.payment;
      case InsightCategory.savings:
        return Icons.savings;
      case InsightCategory.budget:
        return Icons.pie_chart;
      case InsightCategory.cashflow:
        return Icons.account_balance;
      case InsightCategory.investment:
        return Icons.trending_up;
      case InsightCategory.creditCard:
        return Icons.credit_card;
      case InsightCategory.subscription:
        return Icons.notifications;
      case InsightCategory.goal:
        return Icons.flag;
      case InsightCategory.behavior:
        return Icons.psychology;
      default:
        return Icons.lightbulb_outline;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;

    final gamificationInsightsAsync = ref.watch(insightsFutureProvider);
    final gInsights = gamificationInsightsAsync.value ?? [];

    if (gInsights.isEmpty) {
      return const SizedBox.shrink();
    }

    final topInsight = gInsights.first;
    final title = _categoryTitle(topInsight.category);
    final iconData = _categoryIcon(topInsight.category);
    final categoryColor = _categoryColor(topInsight.category, cs);
    final message = topInsight.text;
    final iconEmoji = topInsight.icon;
    final bgIconColor = categoryColor.withValues(alpha: 0.1);

    return AnimatedCard(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(20),
      onTap: () => context.push('/gamification'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(iconData, color: categoryColor, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    title.toUpperCase(),
                    style: tt.labelSmall?.copyWith(
                      color: categoryColor,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: bgIconColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Dica',
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: bgIconColor,
                child: iconEmoji.isNotEmpty
                    ? Text(iconEmoji, style: const TextStyle(fontSize: 20))
                    : Icon(iconData, color: categoryColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      CurrencyFormatter.sanitizeText(message),
                      style: tt.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
