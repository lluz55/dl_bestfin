import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/dashboard/domain/models/dashboard_data.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/chart_semantics.dart';
import 'package:bestfin/features/reports/domain/models/report_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => CurrencyFormatter.valuesHidden = false);

  group('resumos dos gráficos para leitores de tela', () {
    test('receitas e despesas trazem os três valores', () {
      final text = incomeExpenseSummary(
        income: 500000,
        expense: 320000,
        periodLabel: 'dezembro de 2026',
      );
      expect(text, contains('dezembro de 2026'));
      expect(text, contains(CurrencyFormatter.formatCents(500000)));
      expect(text, contains(CurrencyFormatter.formatCents(320000)));
      expect(text, contains(CurrencyFormatter.formatCents(180000)));
    });

    test('modo privacidade nunca lê os valores', () {
      CurrencyFormatter.valuesHidden = true;
      final text = incomeExpenseSummary(
        income: 500000,
        expense: 320000,
        periodLabel: 'mês',
      );
      expect(text, contains('valor oculto'));
      expect(text, isNot(contains('5.000')));
    });

    test('donut cita as três maiores categorias com porcentagem', () {
      final text = spendingDonutSummary(const [
        DashboardCategorySpending(
          category: null,
          amountInCents: 1000,
          percentage: 0.5,
        ),
        DashboardCategorySpending(
          category: null,
          amountInCents: 600,
          percentage: 0.3,
        ),
        DashboardCategorySpending(
          category: null,
          amountInCents: 300,
          percentage: 0.15,
        ),
        DashboardCategorySpending(
          category: null,
          amountInCents: 100,
          percentage: 0.05,
        ),
      ]);
      expect(text, contains('4 categorias'));
      expect(text, contains('50%'));
      expect(text, contains('15%'));
      // Só as três maiores: a de 5% fica de fora.
      expect(text, isNot(contains(' 5%')));
    });

    test('listas vazias têm frase própria', () {
      expect(spendingDonutSummary(const []), contains('sem despesas'));
      expect(categoryRankingSummary(const []), contains('sem despesas'));
      expect(monthlyHistorySummary(const []), contains('sem dados'));
      expect(netWorthSummary(const []), contains('sem dados'));
      expect(cashFlowSummary(const []), contains('sem dados'));
    });

    test('ranking usa "Sem Categoria" quando falta a categoria', () {
      final text = categoryRankingSummary(const [
        CategoryRankingItem(amountInCents: 2500, percentage: 1),
      ]);
      expect(text, contains('Sem Categoria'));
      expect(text, contains('100%'));
    });

    test('histórico mensal descreve o último mês', () {
      final text = monthlyHistorySummary(const [
        MonthlyBar(year: 2026, month: 10, income: 1, expense: 2),
        MonthlyBar(year: 2026, month: 11, income: 300000, expense: 120000),
      ]);
      expect(text, contains('2 meses'));
      expect(text, contains(CurrencyFormatter.formatCents(300000)));
      expect(text, contains(CurrencyFormatter.formatCents(120000)));
    });

    test('patrimônio indica a tendência', () {
      NetWorthPoint p(int day, int value) =>
          NetWorthPoint(date: DateTime(2026, 1, day), netWorth: value);
      expect(netWorthSummary([p(1, 100), p(2, 200)]), contains('em alta'));
      expect(netWorthSummary([p(1, 200), p(2, 100)]), contains('em queda'));
      expect(netWorthSummary([p(1, 100), p(2, 100)]), contains('estável'));
    });

    test('fluxo de caixa soma entradas e saídas e usa o último saldo', () {
      final text = cashFlowSummary([
        CashFlowPoint(
          date: DateTime(2026, 1, 1),
          income: 1000,
          expense: 200,
          cumulativeBalance: 800,
        ),
        CashFlowPoint(
          date: DateTime(2026, 1, 2),
          income: 0,
          expense: 300,
          cumulativeBalance: 500,
        ),
      ]);
      expect(text, contains('2 dias'));
      expect(text, contains(CurrencyFormatter.formatCents(1000)));
      expect(text, contains(CurrencyFormatter.formatCents(500)));
    });
  });
}
