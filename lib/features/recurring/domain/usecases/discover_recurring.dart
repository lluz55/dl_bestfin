import 'dart:math' as math;

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/recurring/domain/models/recurring_rule.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';

/// Janela de análise da descoberta de recorrências, em dias.
const int recurringDiscoveryWindowDays = 180;

/// Ocorrências mínimas para um grupo ser considerado candidato.
const int recurringMinimumOccurrences = 3;

/// Confiança mínima para a sugestão aparecer. Abaixo disso, silêncio.
const double recurringMinimumConfidence = 0.70;

/// Tolerância de regularidade: o desvio absoluto mediano dos intervalos pode
/// valer até 20% do período nominal.
const double recurringRegularityTolerance = 0.20;

/// Limite para considerar o valor "fixo": desvio absoluto mediano das
/// ocorrências até 5% da mediana.
const double recurringFixedValueTolerance = 0.05;

/// Pesos da fórmula de confiança (ver [RecurringSuggestion.confidence]).
const double _occurrenceWeight = 0.40;
const double _regularityWeight = 0.35;
const double _valueStabilityWeight = 0.25;

/// Número de ocorrências a partir do qual o componente de frequência da
/// confiança satura em 1,0.
const double _occurrenceSaturation = 6.0;

/// Variação de valor (fração da mediana) a partir da qual o componente de
/// estabilidade zera na fórmula de confiança.
const double _valueStabilityTolerance = 0.20;

/// Periodicidades reconhecidas pela descoberta, com a faixa de intervalos (em
/// dias) que encaixa cada uma.
///
/// As faixas não se sobrepõem; a mediana dos intervalos precisa cair inteira
/// dentro de uma delas. `RecurringFrequency` (modelo da regra) não tem
/// bimestral nem trimestral — a UI da fase seguinte as representa como
/// `monthly` com `interval` 2 e 3.
enum RecurringPeriodicity {
  weekly(
    label: 'Semanal',
    nominalDays: 7,
    minIntervalDays: 6,
    maxIntervalDays: 8,
  ),
  biweekly(
    label: 'Quinzenal',
    nominalDays: 15,
    minIntervalDays: 14,
    maxIntervalDays: 16,
  ),
  monthly(
    label: 'Mensal',
    nominalDays: 30,
    minIntervalDays: 28,
    maxIntervalDays: 31,
  ),
  bimonthly(
    label: 'Bimestral',
    nominalDays: 60,
    minIntervalDays: 58,
    maxIntervalDays: 62,
  ),
  quarterly(
    label: 'Trimestral',
    nominalDays: 90,
    minIntervalDays: 88,
    maxIntervalDays: 93,
  ),
  yearly(
    label: 'Anual',
    nominalDays: 365,
    minIntervalDays: 360,
    maxIntervalDays: 370,
  );

  const RecurringPeriodicity({
    required this.label,
    required this.nominalDays,
    required this.minIntervalDays,
    required this.maxIntervalDays,
  });

  /// Rótulo em pt-BR.
  final String label;

  /// Período de referência usado na regularidade e no cálculo da próxima data.
  final int nominalDays;

  /// Limite inferior (inclusive) da mediana dos intervalos, em dias.
  final int minIntervalDays;

  /// Limite superior (inclusive) da mediana dos intervalos, em dias.
  final int maxIntervalDays;
}

/// Sugestão de recorrência descoberta no histórico, ainda **não** persistida.
///
/// Nada aqui cria ou altera dados: a UI oferece transformar em regra (com
/// confirmação explícita) ou dispensar. [key] é a chave estável usada para
/// persistir a dispensa e sobrevive a mudanças de valor/descrição do grupo.
class RecurringSuggestion {
  const RecurringSuggestion({
    required this.key,
    required this.description,
    required this.type,
    required this.periodicity,
    required this.suggestedAmountInCents,
    required this.nextDate,
    required this.confidence,
    required this.isFixedAmount,
    required this.occurrenceCount,
    this.categoryId,
    this.categoryName,
    this.accountId,
  });

  /// Chave estável para a dispensa persistida: tipo + identidade do grupo
  /// (entidade ou descrição normalizada) + periodicidade.
  final String key;

  /// Descrição mais frequente do grupo (ou o nome da entidade, quando
  /// carregado).
  final String description;

  final TransactionType type;

  final RecurringPeriodicity periodicity;

  /// Mediana dos valores do grupo, arredondada para centavos.
  final int suggestedAmountInCents;

  /// Próxima data prevista a partir da última ocorrência.
  final DateTime nextDate;

  /// Confiança entre 0,0 e 1,0. Fórmula fixa (nunca abaixo de
  /// [recurringMinimumConfidence] nas sugestões devolvidas):
  ///
  /// ```
  /// confiança = 0,40 × ocorrências
  ///           + 0,35 × regularidade
  ///           + 0,25 × estabilidade do valor
  /// ```
  ///
  /// - ocorrências = `min(1; n / 6)`;
  /// - regularidade = `max(0; 1 − MADintervalos / (0,20 × período))`;
  /// - estabilidade = `max(0; 1 − MADvalores / (0,20 × mediana dos valores))`.
  ///
  /// Assim 3 ocorrências perfeitamente regulares e com valor fixo valem 0,80,
  /// e valores muito instáveis derrubam a sugestão.
  final double confidence;

  /// `true` quando o desvio absoluto mediano dos valores é ≤ 5% da mediana
  /// ("valor fixo"); `false` sugere a mediana e avisa que varia.
  final bool isFixedAmount;

  final int occurrenceCount;

  final String? categoryId;

  /// Nome da categoria, quando a transação veio com a relação carregada.
  final String? categoryName;

  final String? accountId;

  @override
  String toString() =>
      'RecurringSuggestion($key, ${type.name}, ${periodicity.name}, '
      '$suggestedAmountInCents, confiança ${confidence.toStringAsFixed(2)})';
}

/// Descobre lançamentos que parecem recorrentes nos últimos
/// [recurringDiscoveryWindowDays] dias.
///
/// Regras (determinísticas, sem Flutter/I/O e sem `DateTime.now()`):
///  1. só despesas e receitas concluídas e confirmadas;
///  2. fora lançamentos já gerados por regra (`recurringRuleId`) e parcelas
///     (`installmentPlanId`);
///  3. agrupa por entidade (`entityId`) ou, na ausência dela, pela descrição
///     normalizada ([normalizeEntityName]) + tipo; descrições que normalizam
///     para vazio são ignoradas;
///  4. exige [recurringMinimumOccurrences] ocorrências;
///  5. a mediana dos intervalos entre ocorrências consecutivas precisa caber
///     na faixa de uma [RecurringPeriodicity];
///  6. a regularidade exige desvio absoluto mediano dos intervalos ≤
///     [recurringRegularityTolerance] do período nominal;
///  7. sugere a mediana dos valores e marca "fixo" quando o desvio absoluto
///     mediano é ≤ [recurringFixedValueTolerance] da mediana;
///  8. exclui grupos cobertos por regra **ativa** com a mesma periodicidade e
///     a mesma entidade ou descrição normalizada;
///  9. devolve apenas confiança ≥ [recurringMinimumConfidence], ordenado por
///     confiança (desc), ocorrências (desc) e [RecurringSuggestion.key] (asc).
///
/// Datas futuras ou fora da janela são descartadas. Empates de categoria,
/// conta e descrição são resolvidos pelo menor valor lexicográfico, nunca pela
/// ordem de iteração.
List<RecurringSuggestion> discoverRecurring(
  List<TransactionModel> txs,
  List<RecurringRuleModel> existingRules,
  DateTime now,
) {
  final windowStart = _dateOnly(
    now.subtract(const Duration(days: recurringDiscoveryWindowDays)),
  );
  final windowEnd = _dateOnly(now);
  final coverages = _buildRuleCoverages(txs, existingRules);

  final groups = <String, _Group>{};
  for (final tx in txs) {
    if (!tx.isCompleted || !tx.isConfirmed) continue;
    if (tx.type != TransactionType.expense &&
        tx.type != TransactionType.income) {
      continue;
    }
    if (tx.recurringRuleId != null || tx.installmentPlanId != null) continue;

    final date = _dateOnly(tx.date);
    if (date.isBefore(windowStart) || date.isAfter(windowEnd)) continue;

    final entityId = tx.entityId;
    final normalized = normalizeEntityName(tx.description);
    final String identityKey;
    if (entityId != null && entityId.isNotEmpty) {
      identityKey = 'entity:$entityId';
    } else {
      if (normalized.isEmpty) continue;
      identityKey = 'desc:$normalized';
    }

    final groupKey = '${tx.type.name}|$identityKey';
    groups
        .putIfAbsent(
          groupKey,
          () => _Group(
            key: groupKey,
            type: tx.type,
            entityId: entityId,
            normalizedDescription: normalized,
          ),
        )
        .transactions
        .add(tx);
  }

  final suggestions = <RecurringSuggestion>[];
  for (final group in groups.values) {
    final suggestion = _evaluateGroup(group, coverages);
    if (suggestion != null) suggestions.add(suggestion);
  }

  suggestions.sort((a, b) {
    final byConfidence = b.confidence.compareTo(a.confidence);
    if (byConfidence != 0) return byConfidence;
    final byOccurrences = b.occurrenceCount.compareTo(a.occurrenceCount);
    if (byOccurrences != 0) return byOccurrences;
    return a.key.compareTo(b.key);
  });

  return suggestions;
}

class _Group {
  _Group({
    required this.key,
    required this.type,
    required this.entityId,
    required this.normalizedDescription,
  });

  final String key;
  final TransactionType type;
  final String? entityId;
  final String normalizedDescription;
  final List<TransactionModel> transactions = [];
}

class _RuleCoverage {
  const _RuleCoverage({
    required this.periodicity,
    required this.entityIds,
    required this.normalizedDescriptions,
  });

  final RecurringPeriodicity periodicity;
  final Set<String> entityIds;
  final Set<String> normalizedDescriptions;
}

RecurringSuggestion? _evaluateGroup(
  _Group group,
  List<_RuleCoverage> coverages,
) {
  final occurrences = [...group.transactions]
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  if (occurrences.length < recurringMinimumOccurrences) return null;

  final dates = [for (final tx in occurrences) _dateOnly(tx.date)];
  final intervals = <double>[
    for (var i = 1; i < dates.length; i++)
      dates[i].difference(dates[i - 1]).inDays.toDouble(),
  ];

  final medianInterval = _median(intervals);
  final periodicity = _fitPeriodicity(medianInterval);
  if (periodicity == null) return null;

  final intervalDeviation = _median([
    for (final interval in intervals) (interval - medianInterval).abs(),
  ]);
  final maxIntervalDeviation =
      recurringRegularityTolerance * periodicity.nominalDays;
  if (intervalDeviation > maxIntervalDeviation) return null;

  final amounts = [for (final tx in occurrences) tx.amount.toDouble()];
  final medianAmount = _median(amounts);
  final amountDeviation = _median([
    for (final amount in amounts) (amount - medianAmount).abs(),
  ]);
  final isFixedAmount = medianAmount <= 0
      ? amountDeviation == 0
      : amountDeviation <= recurringFixedValueTolerance * medianAmount;

  final occurrenceScore = math.min(
    1.0,
    occurrences.length / _occurrenceSaturation,
  );
  final regularityScore = math.max(
    0.0,
    1.0 - intervalDeviation / maxIntervalDeviation,
  );
  final stabilityScore = medianAmount <= 0
      ? (amountDeviation == 0 ? 1.0 : 0.0)
      : math.max(
          0.0,
          1.0 - amountDeviation / (_valueStabilityTolerance * medianAmount),
        );

  final confidence =
      _occurrenceWeight * occurrenceScore +
      _regularityWeight * regularityScore +
      _valueStabilityWeight * stabilityScore;

  if (confidence < recurringMinimumConfidence) return null;

  if (_isCoveredByRule(group, periodicity, coverages)) return null;

  final lastDate = dates.last;
  final nextDate = _nextDate(lastDate, periodicity);
  final categoryId = _mostFrequent([
    for (final tx in occurrences) tx.categoryId,
  ]);
  final accountId = _mostFrequent([for (final tx in occurrences) tx.accountId]);

  return RecurringSuggestion(
    key: '${group.key}|${periodicity.name}',
    description: _displayDescription(group, occurrences),
    type: group.type,
    periodicity: periodicity,
    suggestedAmountInCents: medianAmount.round(),
    // Aritmética interna em UTC (rápida e imune a fuso/DST); a sugestão volta
    // como data local para a UI.
    nextDate: DateTime(nextDate.year, nextDate.month, nextDate.day),
    confidence: confidence,
    isFixedAmount: isFixedAmount,
    occurrenceCount: occurrences.length,
    categoryId: categoryId,
    categoryName: _categoryName(occurrences, categoryId),
    accountId: accountId,
  );
}

RecurringPeriodicity? _fitPeriodicity(double medianIntervalDays) {
  for (final periodicity in RecurringPeriodicity.values) {
    if (medianIntervalDays >= periodicity.minIntervalDays &&
        medianIntervalDays <= periodicity.maxIntervalDays) {
      return periodicity;
    }
  }
  return null;
}

bool _isCoveredByRule(
  _Group group,
  RecurringPeriodicity periodicity,
  List<_RuleCoverage> coverages,
) {
  for (final coverage in coverages) {
    if (coverage.periodicity != periodicity) continue;

    final sameEntity =
        group.entityId != null && coverage.entityIds.contains(group.entityId);
    final sameDescription =
        group.normalizedDescription.isNotEmpty &&
        coverage.normalizedDescriptions.contains(group.normalizedDescription);
    if (sameEntity || sameDescription) return true;
  }
  return false;
}

List<_RuleCoverage> _buildRuleCoverages(
  List<TransactionModel> txs,
  List<RecurringRuleModel> existingRules,
) {
  final byId = {for (final tx in txs) tx.id: tx};
  final byRule = <String, List<TransactionModel>>{};
  for (final tx in txs) {
    final ruleId = tx.recurringRuleId;
    if (ruleId == null) continue;
    (byRule[ruleId] ??= []).add(tx);
  }
  final coverages = <_RuleCoverage>[];

  for (final rule in existingRules) {
    if (rule.status != RecurringStatus.active) continue;

    final periodicity = _periodicityOfRule(rule);
    if (periodicity == null) continue;

    final entityIds = <String>{};
    final descriptions = <String>{};

    void addTransaction(TransactionModel? tx) {
      if (tx == null) return;
      final entityId = tx.entityId;
      if (entityId != null && entityId.isNotEmpty) entityIds.add(entityId);
      final normalized = normalizeEntityName(tx.description);
      if (normalized.isNotEmpty) descriptions.add(normalized);
    }

    addTransaction(byId[rule.baseTransactionId]);
    final ruleDescription = rule.description;
    if (ruleDescription != null) {
      final normalized = normalizeEntityName(ruleDescription);
      if (normalized.isNotEmpty) descriptions.add(normalized);
    }
    for (final tx in byRule[rule.id] ?? const <TransactionModel>[]) {
      addTransaction(tx);
    }

    if (entityIds.isEmpty && descriptions.isEmpty) continue;
    coverages.add(
      _RuleCoverage(
        periodicity: periodicity,
        entityIds: entityIds,
        normalizedDescriptions: descriptions,
      ),
    );
  }

  return coverages;
}

/// Periodicidade equivalente de uma regra existente, ou `null` quando ela não
/// corresponde a nenhuma faixa descoberta (ex.: diária).
///
/// `weekly` com `interval` 2 é tratada como quinzenal (mesmo espaçamento) e
/// `monthly` com `interval` 2/3 como bimestral/trimestral.
RecurringPeriodicity? _periodicityOfRule(RecurringRuleModel rule) {
  switch (rule.frequency) {
    case RecurringFrequency.daily:
      return null;
    case RecurringFrequency.weekly:
      if (rule.interval == 1) return RecurringPeriodicity.weekly;
      if (rule.interval == 2) return RecurringPeriodicity.biweekly;
      return null;
    case RecurringFrequency.biweekly:
      return rule.interval == 1 ? RecurringPeriodicity.biweekly : null;
    case RecurringFrequency.monthly:
      if (rule.interval == 1) return RecurringPeriodicity.monthly;
      if (rule.interval == 2) return RecurringPeriodicity.bimonthly;
      if (rule.interval == 3) return RecurringPeriodicity.quarterly;
      return null;
    case RecurringFrequency.yearly:
      return rule.interval == 1 ? RecurringPeriodicity.yearly : null;
  }
}

String _displayDescription(_Group group, List<TransactionModel> occurrences) {
  if (group.entityId != null) {
    final entityNames = <String>[];
    for (final tx in occurrences) {
      final name = tx.entity?.name.trim();
      if (name != null && name.isNotEmpty) entityNames.add(name);
    }
    final entityName = _mostFrequent(entityNames);
    if (entityName != null) return entityName;
  }

  final descriptions = [
    for (final tx in occurrences)
      if (tx.description.trim().isNotEmpty) tx.description.trim(),
  ];
  return _mostFrequent(descriptions) ?? '';
}

String? _categoryName(List<TransactionModel> occurrences, String? categoryId) {
  if (categoryId == null) return null;
  for (final tx in occurrences) {
    if (tx.categoryId != categoryId) continue;
    final name = tx.category?.name;
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}

/// Valor mais frequente; empates pelo menor valor lexicográfico. Ignora
/// nulos/vazios.
String? _mostFrequent(List<String?> values) {
  final counts = <String, int>{};
  for (final value in values) {
    if (value == null || value.isEmpty) continue;
    counts[value] = (counts[value] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;

  var best = counts.entries.first;
  for (final entry in counts.entries) {
    if (entry.value > best.value ||
        (entry.value == best.value && entry.key.compareTo(best.key) < 0)) {
      best = entry;
    }
  }
  return best.key;
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Normaliza para o dia, em UTC.
///
/// A aritmética interna usa UTC de ponta a ponta: `DateTime` local faz
/// consulta de fuso a cada construção (≈15 µs), o que dominava o custo com 20
/// mil lançamentos. A data final da sugestão é convertida de volta para local
/// só uma vez, ao montar [RecurringSuggestion.nextDate].
DateTime _dateOnly(DateTime date) {
  return DateTime.utc(date.year, date.month, date.day);
}

/// Próxima ocorrência: dias fixos para semanal/quinzenal e meses de calendário
/// para as demais (preservando o dia do mês, com ajuste no fim do mês).
DateTime _nextDate(DateTime last, RecurringPeriodicity periodicity) {
  switch (periodicity) {
    case RecurringPeriodicity.weekly:
      return last.add(const Duration(days: 7));
    case RecurringPeriodicity.biweekly:
      return last.add(const Duration(days: 15));
    case RecurringPeriodicity.monthly:
      return _addMonths(last, 1);
    case RecurringPeriodicity.bimonthly:
      return _addMonths(last, 2);
    case RecurringPeriodicity.quarterly:
      return _addMonths(last, 3);
    case RecurringPeriodicity.yearly:
      return _addMonths(last, 12);
  }
}

DateTime _addMonths(DateTime date, int months) {
  final monthIndex = date.month - 1 + months;
  final year = date.year + monthIndex ~/ 12;
  final month = monthIndex % 12 + 1;
  final lastDayOfMonth = DateTime.utc(year, month + 1, 0).day;
  final day = date.day <= lastDayOfMonth ? date.day : lastDayOfMonth;
  return DateTime.utc(year, month, day);
}
