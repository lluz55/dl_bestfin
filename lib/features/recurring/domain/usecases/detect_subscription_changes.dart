import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';

enum SubscriptionAlertKind {
  /// Última cobrança acima do valor habitual.
  priceIncrease,

  /// Duas cobranças do mesmo valor em poucos dias.
  duplicateCharge,
}

class SubscriptionAlert {
  const SubscriptionAlert({
    required this.kind,
    required this.description,
    required this.previousAmount,
    required this.currentAmount,
    required this.date,
    required this.transactionId,
  });

  final SubscriptionAlertKind kind;
  final String description;

  /// Valor habitual (mediana das cobranças anteriores), em centavos.
  final int previousAmount;
  final int currentAmount;
  final DateTime date;

  /// Cobrança que disparou o alerta.
  final String transactionId;

  /// Variação percentual sobre o valor habitual.
  double get changeRatio =>
      previousAmount == 0 ? 0 : (currentAmount - previousAmount) / previousAmount;

  /// Chave estável para dispensar o alerta.
  String get key => '${kind.name}|$transactionId';
}

/// Aumento mínimo para alertar: 5% e pelo menos R$ 1,00.
const double kPriceIncreaseMinRatio = 0.05;
const int kPriceIncreaseMinCents = 100;

/// Duas cobranças iguais dentro desta janela contam como duplicadas.
const int kDuplicateWindowDays = 5;

/// Só alerta sobre cobranças recentes.
const int kAlertLookbackDays = 60;

/// Procura, entre despesas concluídas que se repetem mensalmente (mesmo
/// favorecido/descrição, ou mesma regra de recorrência), aumentos de preço e
/// cobranças duplicadas recentes.
List<SubscriptionAlert> detectSubscriptionChanges(
  List<TransactionModel> transactions,
  DateTime now,
) {
  final groups = <String, List<TransactionModel>>{};
  for (final t in transactions) {
    if (t.type != TransactionType.expense || !t.isCompleted) continue;
    if (t.amount <= 0 || t.date.isAfter(now)) continue;
    final key = t.recurringRuleId != null
        ? 'rule:${t.recurringRuleId}'
        : t.entityId != null
        ? 'entity:${t.entityId}'
        : 'desc:${normalizeEntityName(t.description)}';
    groups.putIfAbsent(key, () => []).add(t);
  }

  final cutoff = now.subtract(const Duration(days: kAlertLookbackDays));
  final alerts = <SubscriptionAlert>[];

  for (final list in groups.values) {
    if (list.length < 3) continue;
    list.sort((a, b) => a.date.compareTo(b.date));
    final isRule = list.first.recurringRuleId != null;
    if (!isRule && !_looksMonthly(list)) continue;

    final last = list.last;
    if (last.date.isBefore(cutoff)) continue;

    // Duplicada: penúltima com mesmo valor poucos dias antes da última.
    final prev = list[list.length - 2];
    final gapDays = last.date.difference(prev.date).inDays;
    if (gapDays <= kDuplicateWindowDays && prev.amount == last.amount) {
      alerts.add(
        SubscriptionAlert(
          kind: SubscriptionAlertKind.duplicateCharge,
          description: last.description,
          previousAmount: prev.amount,
          currentAmount: last.amount,
          date: last.date,
          transactionId: last.id,
        ),
      );
      continue;
    }

    final history = list.sublist(0, list.length - 1).map((t) => t.amount);
    final usual = _median(history.toList());
    final diff = last.amount - usual;
    if (diff >= kPriceIncreaseMinCents &&
        diff / usual >= kPriceIncreaseMinRatio) {
      alerts.add(
        SubscriptionAlert(
          kind: SubscriptionAlertKind.priceIncrease,
          description: last.description,
          previousAmount: usual,
          currentAmount: last.amount,
          date: last.date,
          transactionId: last.id,
        ),
      );
    }
  }

  alerts.sort((a, b) => b.date.compareTo(a.date));
  return alerts;
}

/// Intervalo mediano entre cobranças de ~1 mês (25–35 dias), ignorando o
/// último intervalo (que pode ser uma duplicada).
bool _looksMonthly(List<TransactionModel> sorted) {
  final gaps = <int>[
    for (var i = 1; i < sorted.length - 1; i++)
      sorted[i].date.difference(sorted[i - 1].date).inDays,
  ];
  if (gaps.isEmpty) return false;
  final m = _median(gaps);
  return m >= 25 && m <= 35;
}

int _median(List<int> values) {
  final s = [...values]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : ((s[mid - 1] + s[mid]) / 2).round();
}
