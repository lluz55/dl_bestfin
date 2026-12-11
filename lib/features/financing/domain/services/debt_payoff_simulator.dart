import 'dart:math' as math;

/// Uma dívida a ser quitada na simulação. Valores em centavos.
class PayoffDebt {
  const PayoffDebt({
    required this.id,
    required this.name,
    required this.balance,
    required this.monthlyRate,
    required this.minPayment,
  });

  final String id;
  final String name;

  /// Saldo devedor atual, em centavos.
  final int balance;

  /// Taxa de juros mensal como fração (ex.: 0.015 para 1,5% a.m.).
  final double monthlyRate;

  /// Pagamento mínimo mensal (parcela contratual), em centavos.
  final int minPayment;
}

/// Ordem em que o dinheiro extra é direcionado.
enum PayoffStrategy {
  /// Maior taxa de juros primeiro — minimiza o total de juros.
  avalanche,

  /// Menor saldo primeiro — quita dívidas mais cedo (ganho psicológico).
  snowball,
}

/// Mês (1-based) em que cada dívida foi quitada.
class DebtPayoffMilestone {
  const DebtPayoffMilestone({
    required this.debtId,
    required this.name,
    required this.month,
    required this.interestPaid,
  });

  final String debtId;
  final String name;
  final int month;
  final int interestPaid;
}

class PayoffResult {
  const PayoffResult({
    required this.months,
    required this.totalInterest,
    required this.totalPaid,
    required this.milestones,
    required this.completed,
  });

  /// Meses até quitar tudo (ou o limite simulado, se [completed] for falso).
  final int months;
  final int totalInterest;
  final int totalPaid;

  /// Dívidas na ordem em que foram quitadas.
  final List<DebtPayoffMilestone> milestones;

  /// Falso quando o orçamento mensal não cobre os juros e a simulação
  /// atingiu o limite de meses sem zerar as dívidas.
  final bool completed;
}

/// Simula a quitação de dívidas com um orçamento mensal fixo: a soma dos
/// mínimos mais [extraMonthly]. Quando uma dívida é quitada, o mínimo dela
/// passa a reforçar a próxima da fila (efeito "bola de neve").
PayoffResult simulateDebtPayoff(
  List<PayoffDebt> debts, {
  required PayoffStrategy strategy,
  int extraMonthly = 0,
  int maxMonths = 600,
}) {
  final active = debts.where((d) => d.balance > 0).toList();
  final balances = {for (final d in active) d.id: d.balance};
  final interestByDebt = {for (final d in active) d.id: 0};
  final budget =
      active.fold<int>(0, (s, d) => s + d.minPayment) + math.max<int>(0, extraMonthly);

  final order = [...active]
    ..sort((a, b) {
      final c = strategy == PayoffStrategy.avalanche
          ? b.monthlyRate.compareTo(a.monthlyRate)
          : a.balance.compareTo(b.balance);
      return c != 0 ? c : a.id.compareTo(b.id);
    });

  final milestones = <DebtPayoffMilestone>[];
  var totalInterest = 0;
  var totalPaid = 0;
  var month = 0;

  while (balances.values.any((b) => b > 0) && month < maxMonths) {
    month++;
    for (final d in order) {
      final b = balances[d.id]!;
      if (b <= 0) continue;
      final interest = (b * d.monthlyRate).round();
      balances[d.id] = b + interest;
      interestByDebt[d.id] = interestByDebt[d.id]! + interest;
      totalInterest += interest;
    }

    var available = budget;
    // Mínimos primeiro.
    for (final d in order) {
      final b = balances[d.id]!;
      if (b <= 0) continue;
      final int pay = math.min(math.min(d.minPayment, b), available);
      balances[d.id] = b - pay;
      available -= pay;
      totalPaid += pay;
    }
    // Sobra vai para a dívida-alvo, na ordem da estratégia.
    for (final d in order) {
      if (available <= 0) break;
      final b = balances[d.id]!;
      if (b <= 0) continue;
      final int pay = math.min(b, available);
      balances[d.id] = b - pay;
      available -= pay;
      totalPaid += pay;
    }

    for (final d in order) {
      if (balances[d.id]! <= 0 &&
          !milestones.any((m) => m.debtId == d.id)) {
        milestones.add(
          DebtPayoffMilestone(
            debtId: d.id,
            name: d.name,
            month: month,
            interestPaid: interestByDebt[d.id]!,
          ),
        );
      }
    }
  }

  return PayoffResult(
    months: month,
    totalInterest: totalInterest,
    totalPaid: totalPaid,
    milestones: milestones,
    completed: balances.values.every((b) => b <= 0),
  );
}

/// Parcela da tabela Price para [balance] em [n] meses à taxa [rate].
int pricePayment(int balance, double rate, int n) {
  if (n <= 0) return balance;
  if (rate <= 0) return (balance / n).ceil();
  final f = math.pow(1 + rate, n);
  return (balance * rate * f / (f - 1)).ceil();
}
