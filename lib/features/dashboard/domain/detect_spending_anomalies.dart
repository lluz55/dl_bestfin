import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';

// ── Limiares (constantes nomeadas num só lugar) ─────────────────────────────

/// Quantos meses anteriores formam a referência do gasto por categoria.
const int spendingAnomalyHistoryMonths = 6;

/// Quantos desvios absolutos medianos acima da mediana disparam o alerta de
/// categoria.
const double spendingAnomalyMadMultiplier = 3.0;

/// Variação mínima em centavos para um alerta de categoria (R$ 50,00).
const int spendingAnomalyMinimumAbsoluteCents = 5000;

/// Variação mínima relativa para um alerta de categoria (30%).
const double spendingAnomalyMinimumRelativeChange = 0.30;

/// Meses com movimento exigidos para a categoria ter histórico confiável.
const int spendingAnomalyMinimumMonthsWithActivity = 3;

/// Janela de análise do lançamento isolado, em dias.
const int spendingAnomalyIsolatedWindowDays = 180;

/// Quantos desvios absolutos medianos acima da mediana disparam o alerta de
/// lançamento isolado.
const double spendingAnomalyIsolatedMadMultiplier = 5.0;

/// Lançamentos mínimos na categoria para avaliar um lançamento isolado.
const int spendingAnomalyIsolatedMinimumTransactions = 10;

/// Chave interna para despesas sem categoria.
const String _noCategoryKey = '__no_category__';

/// Tipo de anomalia de gasto detectada.
enum SpendingAnomalyKind {
  /// O total da categoria no mês corrente (até hoje) está acima do padrão
  /// histórico.
  categoryAbovePattern,

  /// Um lançamento isolado está muito acima do padrão da categoria.
  isolatedTransaction,
}

/// Anomalia de gasto **sem texto**: só dados tipados. A frase é
/// responsabilidade de `InsightNlgService`.
///
/// - [currentAmountInCents]: total atual da categoria no mês ou valor do
///   lançamento isolado.
/// - [referenceAmountInCents]: mediana histórica usada como referência.
/// - [variationInCents]: `current - reference`.
/// - [variationPercent]: `variation / reference` (0,30 = +30%).
///
/// Em [SpendingAnomalyKind.isolatedTransaction], [transactionId] identifica o
/// lançamento.
class SpendingAnomaly {
  const SpendingAnomaly({
    required this.kind,
    required this.categoryId,
    required this.categoryName,
    required this.currentAmountInCents,
    required this.referenceAmountInCents,
    required this.variationInCents,
    required this.variationPercent,
    this.transactionId,
  });

  final SpendingAnomalyKind kind;
  final String? categoryId;
  final String categoryName;
  final int currentAmountInCents;
  final int referenceAmountInCents;
  final int variationInCents;
  final double variationPercent;
  final String? transactionId;

  @override
  bool operator ==(Object other) =>
      other is SpendingAnomaly &&
      other.kind == kind &&
      other.categoryId == categoryId &&
      other.categoryName == categoryName &&
      other.currentAmountInCents == currentAmountInCents &&
      other.referenceAmountInCents == referenceAmountInCents &&
      other.variationInCents == variationInCents &&
      other.variationPercent == variationPercent &&
      other.transactionId == transactionId;

  @override
  int get hashCode => Object.hash(
    kind,
    categoryId,
    categoryName,
    currentAmountInCents,
    referenceAmountInCents,
    variationInCents,
    variationPercent,
    transactionId,
  );

  /// Sem valores monetários: este objeto não deve vazar dados em logs.
  @override
  String toString() =>
      'SpendingAnomaly(${kind.name}, categoria: ${categoryId ?? 'sem'})';
}

/// Detecta gastos fora do padrão no histórico, de forma determinística e sem
/// Flutter, I/O ou `DateTime.now()`.
///
/// Duas análises independentes:
///
///  1. **Categoria acima do padrão** — total do mês corrente até [now],
///     comparado à mediana dos totais até o **mesmo dia** nos
///     [spendingAnomalyHistoryMonths] meses anteriores. Alerta quando excede a
///     mediana em mais de [spendingAnomalyMadMultiplier] desvios absolutos
///     medianos, em pelo menos [spendingAnomalyMinimumAbsoluteCents] e
///     [spendingAnomalyMinimumRelativeChange], e a categoria tem pelo menos
///     [spendingAnomalyMinimumMonthsWithActivity] meses com movimento. A
///     mediana/desvio consideram apenas os meses com movimento (> 0), para
///     que meses em que a categoria não existia não abaixem artificialmente a
///     referência.
///  2. **Lançamento isolado** — despesa cujo valor excede a mediana +
///     [spendingAnomalyIsolatedMadMultiplier] desvios absolutos medianos das
///     despesas da mesma categoria nos últimos
///     [spendingAnomalyIsolatedWindowDays] dias. A categoria precisa ter pelo
///     menos [spendingAnomalyIsolatedMinimumTransactions] lançamentos na
///     janela (o próprio lançamento participa da estatística).
///
/// Entram apenas despesas concluídas e confirmadas. Ficam de fora
/// transferências, parcelas de plano (`installmentPlanId`) e lançamentos
/// gerados por regra recorrente (`recurringRuleId`), além de datas futuras.
///
/// Saída ordenada: anomalias de categoria (variação decrescente, depois
/// `categoryId`) seguidas das anomalias de lançamento isolado (variação
/// decrescente, depois `transactionId`). Nenhuma ordem depende da ordem de
/// iteração da entrada.
List<SpendingAnomaly> detectSpendingAnomalies(
  List<TransactionModel> transactions,
  DateTime now,
) {
  final today = DateTime.utc(now.year, now.month, now.day);
  final isolatedStart = today.subtract(
    const Duration(days: spendingAnomalyIsolatedWindowDays),
  );

  // Limite de dias de cada mês anterior (offset 1 = mês passado).
  final historyDayCuts = <int>[];
  for (var offset = 1; offset <= spendingAnomalyHistoryMonths; offset++) {
    final monthDate = DateTime.utc(now.year, now.month - offset, 1);
    final lastDay = DateTime.utc(monthDate.year, monthDate.month + 1, 0).day;
    historyDayCuts.add(now.day < lastDay ? now.day : lastDay);
  }

  final currentTotals = <String, int>{};
  final historyTotals = <String, List<int>>{};
  final categoryNames = <String, String>{};
  final isolatedByCategory = <String, List<TransactionModel>>{};

  for (final tx in transactions) {
    if (!_isEligibleExpense(tx)) continue;

    final date = tx.date;
    final txDay = DateTime.utc(date.year, date.month, date.day);
    if (txDay.isAfter(today)) continue;

    final categoryKey = tx.categoryId ?? _noCategoryKey;
    final categoryName = tx.category?.displayName;
    if (categoryName != null && categoryName.isNotEmpty) {
      categoryNames[categoryKey] = categoryName;
    }

    final monthOffset = (now.year - date.year) * 12 + (now.month - date.month);
    if (monthOffset == 0) {
      currentTotals[categoryKey] =
          (currentTotals[categoryKey] ?? 0) + tx.amount;
    } else if (monthOffset >= 1 &&
        monthOffset <= spendingAnomalyHistoryMonths &&
        date.day <= historyDayCuts[monthOffset - 1]) {
      final totals = historyTotals.putIfAbsent(
        categoryKey,
        () => List<int>.filled(spendingAnomalyHistoryMonths, 0),
      );
      totals[monthOffset - 1] += tx.amount;
    }

    if (!txDay.isBefore(isolatedStart)) {
      (isolatedByCategory[categoryKey] ??= []).add(tx);
    }
  }

  final categoryAnomalies = <SpendingAnomaly>[];
  for (final entry in currentTotals.entries) {
    final history = historyTotals[entry.key];
    if (history == null) continue;

    final activeMonths = [
      for (final total in history)
        if (total > 0) total,
    ];
    if (activeMonths.length < spendingAnomalyMinimumMonthsWithActivity) {
      continue;
    }

    final median = _median(activeMonths);
    if (median <= 0) continue;
    final reference = median.round();

    final deviations = [
      for (final total in activeMonths) (total - median).abs(),
    ];
    final mad = _median(deviations);
    final current = entry.value;
    final variation = current - reference;

    if (variation <= spendingAnomalyMadMultiplier * mad) continue;
    if (variation < spendingAnomalyMinimumAbsoluteCents) continue;
    if (current < median * (1 + spendingAnomalyMinimumRelativeChange)) {
      continue;
    }

    categoryAnomalies.add(
      SpendingAnomaly(
        kind: SpendingAnomalyKind.categoryAbovePattern,
        categoryId: entry.key == _noCategoryKey ? null : entry.key,
        categoryName: categoryNames[entry.key] ?? 'Sem categoria',
        currentAmountInCents: current,
        referenceAmountInCents: reference,
        variationInCents: variation,
        variationPercent: variation / reference,
      ),
    );
  }

  categoryAnomalies.sort((a, b) {
    final byVariation = b.variationInCents.compareTo(a.variationInCents);
    if (byVariation != 0) return byVariation;
    return (a.categoryId ?? '').compareTo(b.categoryId ?? '');
  });

  final isolatedAnomalies = <SpendingAnomaly>[];
  for (final entry in isolatedByCategory.entries) {
    final categoryTransactions = entry.value;
    if (categoryTransactions.length <
        spendingAnomalyIsolatedMinimumTransactions) {
      continue;
    }

    final amounts = [for (final tx in categoryTransactions) tx.amount];
    final median = _median(amounts);
    if (median <= 0) continue;
    final reference = median.round();

    final deviations = [for (final amount in amounts) (amount - median).abs()];
    final mad = _median(deviations);
    final threshold = median + spendingAnomalyIsolatedMadMultiplier * mad;

    for (final tx in categoryTransactions) {
      if (tx.amount <= threshold) continue;
      final variation = tx.amount - reference;

      isolatedAnomalies.add(
        SpendingAnomaly(
          kind: SpendingAnomalyKind.isolatedTransaction,
          categoryId: entry.key == _noCategoryKey ? null : entry.key,
          categoryName: categoryNames[entry.key] ?? 'Sem categoria',
          currentAmountInCents: tx.amount,
          referenceAmountInCents: reference,
          variationInCents: variation,
          variationPercent: variation / reference,
          transactionId: tx.id,
        ),
      );
    }
  }

  isolatedAnomalies.sort((a, b) {
    final byVariation = b.variationInCents.compareTo(a.variationInCents);
    if (byVariation != 0) return byVariation;
    return (a.transactionId ?? '').compareTo(b.transactionId ?? '');
  });

  return [...categoryAnomalies, ...isolatedAnomalies];
}

bool _isEligibleExpense(TransactionModel tx) {
  return tx.type == TransactionType.expense &&
      tx.isCompleted &&
      tx.isConfirmed &&
      tx.installmentPlanId == null &&
      tx.recurringRuleId == null;
}

/// Mediana de uma lista numérica (par: média dos dois centrais). Devolve 0
/// para lista vazia.
double _median(List<num> values) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle].toDouble();
  return (sorted[middle - 1] + sorted[middle]) / 2;
}
