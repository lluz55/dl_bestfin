import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/budgets/domain/models/budget_model.dart';
import 'package:bestfin/features/cashflow/domain/models/cashflow_projection.dart';

/// Alerta financeiro a ser notificado uma única vez (por [key]).
class FinancialAlert {
  const FinancialAlert({
    required this.key,
    required this.title,
    required this.body,
  });

  /// Identifica o alerta para não notificar de novo o mesmo evento.
  final String key;
  final String title;
  final String body;
}

/// Avalia orçamentos e projeção de saldo contra os limiares do usuário.
///
/// - [budgetThresholdPercent]: alerta quando o gasto de um orçamento do mês
///   atinge esta porcentagem (0 desliga). Um alerta por orçamento/mês/limiar;
///   ao estourar 100% sai um segundo alerta.
/// - [lowBalanceDays]: alerta se o saldo projetado ficar negativo nos
///   próximos N dias (0 desliga). Um alerta por data de virada.
List<FinancialAlert> evaluateFinancialAlerts({
  required List<BudgetModel> budgets,
  required CashFlowProjection? projection,
  required DateTime now,
  required int budgetThresholdPercent,
  required int lowBalanceDays,
}) {
  final alerts = <FinancialAlert>[];

  if (budgetThresholdPercent > 0) {
    for (final b in budgets) {
      if (b.totalBudget <= 0) continue;
      final pct = (b.progress * 100).floor();
      final period = '${b.year}-${b.month}';
      if (b.isOverBudget) {
        alerts.add(
          FinancialAlert(
            key: 'budget|${b.id}|$period|over',
            title: 'Orçamento estourado: ${b.displayName}',
            body:
                'Gasto de ${CurrencyFormatter.formatCents(b.spent, ignoreVisibility: true)} '
                'de ${CurrencyFormatter.formatCents(b.totalBudget, ignoreVisibility: true)}.',
          ),
        );
      } else if (pct >= budgetThresholdPercent) {
        alerts.add(
          FinancialAlert(
            key: 'budget|${b.id}|$period|$budgetThresholdPercent',
            title: '${b.displayName}: $pct% do orçamento usado',
            body:
                'Restam ${CurrencyFormatter.formatCents(b.available, ignoreVisibility: true)} para este mês.',
          ),
        );
      }
    }
  }

  if (lowBalanceDays > 0 && projection != null) {
    final today = DateTime(now.year, now.month, now.day);
    final limit = today.add(Duration(days: lowBalanceDays));
    for (final p in projection.points) {
      if (p.date.isBefore(today) || p.date.isAfter(limit)) continue;
      if (p.cumulativeBalance < 0) {
        final d = p.date;
        final days = DateTime(d.year, d.month, d.day).difference(today).inDays;
        alerts.add(
          FinancialAlert(
            key: 'lowbal|${d.year}-${d.month}-${d.day}',
            title: 'Saldo projetado negativo',
            body: days == 0
                ? 'Seu saldo projetado fica negativo hoje.'
                : 'Seu saldo projetado fica negativo em $days ${days == 1 ? 'dia' : 'dias'} '
                      '(${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}).',
          ),
        );
        break;
      }
    }
  }

  return alerts;
}
