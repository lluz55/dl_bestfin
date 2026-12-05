import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/reports/domain/models/report_models.dart';

/// Resumos textuais dos gráficos do dashboard, lidos por leitores de tela no
/// lugar do desenho (que não tem conteúdo semântico próprio).
///
/// Funções puras: respeitam o modo privacidade (`CurrencyFormatter.valuesHidden`)
/// e não dependem de `BuildContext`.

String _money(int cents) => CurrencyFormatter.valuesHidden
    ? 'valor oculto'
    : CurrencyFormatter.formatCents(cents);

String _percent(double fraction) => '${(fraction * 100).round()}%';

String incomeExpenseSummary({
  required int income,
  required int expense,
  required String periodLabel,
}) {
  return 'Receitas e despesas, $periodLabel: receitas ${_money(income)}, '
      'despesas ${_money(expense)}, saldo ${_money(income - expense)}.';
}

String spendingDonutSummary(List<DashboardCategorySpending> items) {
  if (items.isEmpty) return 'Gastos por categoria: sem despesas no período.';
  final top = items
      .take(3)
      .map((e) => '${e.categoryName} ${_percent(e.percentage)}')
      .join(', ');
  return 'Gastos por categoria, ${items.length} categorias. Maiores: $top.';
}

String categoryRankingSummary(List<CategoryRankingItem> items) {
  if (items.isEmpty) return 'Ranking de categorias: sem despesas no período.';
  final top = items
      .take(3)
      .map(
        (e) =>
            '${e.category?.displayName ?? 'Sem Categoria'} '
            '${_money(e.amountInCents)} (${_percent(e.percentage)})',
      )
      .join(', ');
  return 'Ranking de categorias. Maiores gastos: $top.';
}

String monthlyHistorySummary(List<MonthlyBar> bars) {
  if (bars.isEmpty) return 'Histórico mensal: sem dados no período.';
  final last = bars.last;
  final lastLabel = DateFormatter.formatFullMonthYear(
    DateTime(last.year, last.month),
  );
  return 'Histórico mensal de receitas e despesas, ${bars.length} meses. '
      'Em $lastLabel: receitas ${_money(last.income)}, '
      'despesas ${_money(last.expense)}.';
}

String netWorthSummary(List<NetWorthPoint> points) {
  if (points.isEmpty) return 'Evolução patrimonial: sem dados no período.';
  final first = points.first;
  final last = points.last;
  final trend = last.netWorth > first.netWorth
      ? 'em alta'
      : last.netWorth < first.netWorth
      ? 'em queda'
      : 'estável';
  return 'Evolução patrimonial, $trend: de ${_money(first.netWorth)} em '
      '${DateFormatter.formatDate(first.date)} para '
      '${_money(last.netWorth)} em ${DateFormatter.formatDate(last.date)}.';
}

String cashFlowSummary(List<CashFlowPoint> points) {
  if (points.isEmpty) return 'Fluxo de caixa: sem dados no período.';
  var income = 0;
  var expense = 0;
  for (final point in points) {
    income += point.income;
    expense += point.expense;
  }
  return 'Fluxo de caixa diário, ${points.length} dias: '
      'entradas ${_money(income)}, saídas ${_money(expense)}, '
      'saldo acumulado ${_money(points.last.cumulativeBalance)}.';
}
