import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/features/dashboard/domain/detect_spending_anomalies.dart';
import 'package:bestfin/features/recurring/domain/usecases/discover_recurring.dart';

/// Quantos insights o card do dashboard exibe no máximo.
const int maxDashboardInsights = 3;

/// Orçamentos com gasto a partir desta fração do limite entram nos insights
/// ("perto do limite").
const double budgetNearLimitThreshold = 0.80;

/// Variação (fração) abaixo da qual o resumo considera as despesas estáveis.
const double _summaryStableChangeThreshold = 0.05;

/// Tipo do insight — a ordem do enum é a prioridade de exibição:
/// anomalia > orçamento > recorrência > resumo.
enum DashboardInsightKind { anomaly, budget, recurrence, summary }

/// Urgência do insight, usada só para a apresentação.
enum InsightSeverity { info, warning, critical }

/// Destino de navegação de um insight (a navegação em si é do pacote de UI).
enum InsightRouteType { category, budget, recurringList, dashboard }

/// Rota tipada e simples. [targetId] é o id da categoria/orçamento quando
/// [type] é [InsightRouteType.category] ou [InsightRouteType.budget].
class InsightRoute {
  const InsightRoute(this.type, {this.targetId});

  final InsightRouteType type;
  final String? targetId;

  @override
  bool operator ==(Object other) =>
      other is InsightRoute && other.type == type && other.targetId == targetId;

  @override
  int get hashCode => Object.hash(type, targetId);

  @override
  String toString() => 'InsightRoute(${type.name}, $targetId)';
}

/// Insight pronto para exibição: frase em pt-BR + metadados. Nenhum widget é
/// criado aqui.
class DashboardInsight {
  const DashboardInsight({
    required this.kind,
    required this.severity,
    required this.text,
    required this.route,
  });

  final DashboardInsightKind kind;
  final InsightSeverity severity;
  final String text;
  final InsightRoute route;

  @override
  bool operator ==(Object other) =>
      other is DashboardInsight &&
      other.kind == kind &&
      other.severity == severity &&
      other.text == text &&
      other.route == route;

  @override
  int get hashCode => Object.hash(kind, severity, text, route);

  @override
  String toString() =>
      'DashboardInsight(${kind.name}, ${severity.name}, rota: $route)';
}

/// Resumo do período já calculado pelos providers.
class InsightPeriodSummary {
  const InsightPeriodSummary({
    required this.incomeInCents,
    required this.expenseInCents,
    required this.balanceInCents,
    this.expenseChangePercent,
  });

  final int incomeInCents;
  final int expenseInCents;
  final int balanceInCents;

  /// Variação percentual das despesas contra o período anterior
  /// (0,10 = +10%). `null` quando não há período anterior comparável.
  final double? expenseChangePercent;
}

/// Uma das maiores categorias de gasto do período.
class InsightTopCategory {
  const InsightTopCategory({
    required this.categoryId,
    required this.categoryName,
    required this.amountInCents,
    this.changePercent,
  });

  final String categoryId;
  final String categoryName;
  final int amountInCents;

  /// Variação percentual contra o período anterior, quando conhecida.
  final double? changePercent;
}

/// Orçamento já com gasto e limite calculados pelo provider de orçamentos.
///
/// É deliberadamente um tipo primitivo simples para o domínio não depender de
/// `BudgetModel` nem de Riverpod. O serviço filtra os que estão a partir de
/// [budgetNearLimitThreshold] do limite.
class InsightBudgetStatus {
  const InsightBudgetStatus({
    required this.budgetId,
    required this.name,
    required this.spentInCents,
    required this.limitInCents,
  });

  final String budgetId;
  final String name;
  final int spentInCents;
  final int limitInCents;

  double get progress => limitInCents <= 0 ? 0.0 : spentInCents / limitInCents;
}

/// Entrada completa do serviço de NLG: apenas primitivos/tipos de domínio já
/// calculados. Nada é lido do banco e nenhum `DateTime.now()` é chamado.
class InsightNlgInput {
  const InsightNlgInput({
    required this.now,
    this.privacyMode = false,
    this.summary,
    this.topCategories = const [],
    this.anomalies = const [],
    this.pendingRecurrences = const [],
    this.budgets = const [],
  });

  /// Data de referência — também escolhe, de forma determinística, a variação
  /// fixa de cada template.
  final DateTime now;

  /// Quando `true`, todos os valores monetários são mascarados com `•••••`.
  /// (O [CurrencyFormatter.valuesHidden] global, usado pelo `AmountDisplay`,
  /// também é respeitado.)
  final bool privacyMode;

  final InsightPeriodSummary? summary;
  final List<InsightTopCategory> topCategories;
  final List<SpendingAnomaly> anomalies;

  /// Recorrências descobertas e ainda não dispensadas/transformadas em regra
  /// (saída de `discoverRecurring`).
  final List<RecurringSuggestion> pendingRecurrences;

  /// Orçamentos do período corrente; o serviço só aproveita os que estão
  /// perto do limite ([budgetNearLimitThreshold]).
  final List<InsightBudgetStatus> budgets;
}

/// Transforma primitivos já calculados em até [maxDashboardInsights] frases
/// de insight em pt-BR.
///
/// Regras:
///  - prioridade: anomalia > orçamento > recorrência > resumo;
///  - no máximo [maxDashboardInsights] itens;
///  - textos determinísticos: a variação de template é escolhida pelo dia do
///    mês de [InsightNlgInput.now];
///  - valores monetários usam [CurrencyFormatter] e são mascarados no modo
///    privacidade;
///  - listas de entrada fora de ordem produzem a mesma saída (ordenação fixa
///    por variação/confiança e, em empate, por id).
class InsightNlgService {
  const InsightNlgService();

  List<DashboardInsight> generate(InsightNlgInput input) {
    final insights = <DashboardInsight>[
      ..._anomalyInsights(input),
      ..._budgetInsights(input),
      ..._recurrenceInsights(input),
      ..._summaryInsights(input),
    ];

    if (insights.length <= maxDashboardInsights) return insights;
    return insights.sublist(0, maxDashboardInsights);
  }

  // ── Anomalias ────────────────────────────────────────────────────────────

  Iterable<DashboardInsight> _anomalyInsights(InsightNlgInput input) sync* {
    final anomalies = [...input.anomalies]
      ..sort((a, b) {
        final byKind = a.kind.index.compareTo(b.kind.index);
        if (byKind != 0) return byKind;
        final byVariation = b.variationInCents.compareTo(a.variationInCents);
        if (byVariation != 0) return byVariation;
        return (a.transactionId ?? a.categoryId ?? '').compareTo(
          b.transactionId ?? b.categoryId ?? '',
        );
      });

    for (final anomaly in anomalies) {
      final values = {
        'categoria': anomaly.categoryName,
        'atual': _money(anomaly.currentAmountInCents, input.privacyMode),
        'referencia': _money(anomaly.referenceAmountInCents, input.privacyMode),
        'percentual': (anomaly.variationPercent * 100).round().abs().toString(),
      };

      final templates = anomaly.kind == SpendingAnomalyKind.categoryAbovePattern
          ? _categoryAnomalyTemplates
          : _isolatedAnomalyTemplates;

      yield DashboardInsight(
        kind: DashboardInsightKind.anomaly,
        severity: InsightSeverity.warning,
        text: _render(_pick(templates, input.now.day), values),
        route: InsightRoute(
          InsightRouteType.category,
          targetId: anomaly.categoryId,
        ),
      );
    }
  }

  // ── Orçamentos ───────────────────────────────────────────────────────────

  Iterable<DashboardInsight> _budgetInsights(InsightNlgInput input) sync* {
    final budgets =
        input.budgets
            .where(
              (budget) =>
                  budget.limitInCents > 0 &&
                  budget.progress >= budgetNearLimitThreshold,
            )
            .toList()
          ..sort((a, b) {
            final byProgress = b.progress.compareTo(a.progress);
            if (byProgress != 0) return byProgress;
            return a.budgetId.compareTo(b.budgetId);
          });

    for (final budget in budgets) {
      final values = {
        'nome': budget.name,
        'gasto': _money(budget.spentInCents, input.privacyMode),
        'limite': _money(budget.limitInCents, input.privacyMode),
        'percentual': (budget.progress * 100).round().toString(),
      };

      yield DashboardInsight(
        kind: DashboardInsightKind.budget,
        severity: budget.progress >= 1.0
            ? InsightSeverity.critical
            : InsightSeverity.warning,
        text: _render(_pick(_budgetTemplates, input.now.day), values),
        route: InsightRoute(InsightRouteType.budget, targetId: budget.budgetId),
      );
    }
  }

  // ── Recorrências ─────────────────────────────────────────────────────────

  Iterable<DashboardInsight> _recurrenceInsights(InsightNlgInput input) sync* {
    final recurrences = [...input.pendingRecurrences]
      ..sort((a, b) {
        final byConfidence = b.confidence.compareTo(a.confidence);
        if (byConfidence != 0) return byConfidence;
        final byOccurrences = b.occurrenceCount.compareTo(a.occurrenceCount);
        if (byOccurrences != 0) return byOccurrences;
        return a.key.compareTo(b.key);
      });

    for (final recurrence in recurrences) {
      final values = {
        'descricao': recurrence.description,
        'periodicidade': recurrence.periodicity.label.toLowerCase(),
        'n': recurrence.occurrenceCount.toString(),
        'valor': _money(recurrence.suggestedAmountInCents, input.privacyMode),
      };

      yield DashboardInsight(
        kind: DashboardInsightKind.recurrence,
        severity: InsightSeverity.info,
        text: _render(_pick(_recurrenceTemplates, input.now.day), values),
        route: const InsightRoute(InsightRouteType.recurringList),
      );
    }
  }

  // ── Resumo ───────────────────────────────────────────────────────────────

  Iterable<DashboardInsight> _summaryInsights(InsightNlgInput input) sync* {
    final summary = input.summary;
    if (summary == null) return;
    if (summary.incomeInCents == 0 && summary.expenseInCents == 0) return;

    final topCategories = [...input.topCategories]
      ..sort((a, b) {
        final byAmount = b.amountInCents.compareTo(a.amountInCents);
        if (byAmount != 0) return byAmount;
        return a.categoryId.compareTo(b.categoryId);
      });
    final top = topCategories.isEmpty ? null : topCategories.first;

    final values = {
      'receita': _money(summary.incomeInCents, input.privacyMode),
      'despesa': _money(summary.expenseInCents, input.privacyMode),
      'saldo': _money(summary.balanceInCents, input.privacyMode),
    };

    final buffer = StringBuffer(
      _render(_pick(_summaryTemplates, input.now.day), values),
    );

    final change = summary.expenseChangePercent;
    if (change != null) {
      if (change.abs() < _summaryStableChangeThreshold) {
        buffer.write(
          ' As despesas ficaram estáveis em relação ao período anterior.',
        );
      } else {
        final direction = change > 0 ? 'subiram' : 'caíram';
        final percent = (change * 100).abs().round();
        buffer.write(
          ' As despesas $direction $percent% em relação ao período anterior.',
        );
      }
    }

    if (top != null) {
      buffer.write(
        ' Maior gasto: ${top.categoryName} '
        '(${_money(top.amountInCents, input.privacyMode)})',
      );
      final topChange = top.changePercent;
      if (topChange != null &&
          topChange.abs() >= _summaryStableChangeThreshold) {
        final direction = topChange > 0 ? 'acima' : 'abaixo';
        final percent = (topChange * 100).abs().round();
        buffer.write(', $percent% $direction do período anterior.');
      } else {
        buffer.write('.');
      }
    }

    yield DashboardInsight(
      kind: DashboardInsightKind.summary,
      severity: summary.balanceInCents < 0
          ? InsightSeverity.warning
          : InsightSeverity.info,
      text: buffer.toString(),
      route: top == null
          ? const InsightRoute(InsightRouteType.dashboard)
          : InsightRoute(InsightRouteType.category, targetId: top.categoryId),
    );
  }

  // ── Formatação ───────────────────────────────────────────────────────────

  String _money(int cents, bool privacyMode) {
    if (privacyMode || CurrencyFormatter.valuesHidden) return 'R\$ •••••';
    return CurrencyFormatter.formatCents(cents, ignoreVisibility: true);
  }

  /// Escolha determinística de variação: o dia do mês de `now` decide.
  String _pick(List<String> templates, int seed) {
    return templates[seed % templates.length];
  }

  String _render(String template, Map<String, String> values) {
    var result = template;
    for (final entry in values.entries) {
      result = result.replaceAll('{${entry.key}}', entry.value);
    }
    return result;
  }
}

const List<String> _categoryAnomalyTemplates = [
  'Gasto em {categoria} acima do padrão: {atual} neste mês, contra '
      '{referencia} normalmente (+{percentual}%).',
  '{categoria} já soma {atual} neste mês — {percentual}% acima do habitual '
      '({referencia}).',
  'Atenção com {categoria}: {atual} até agora, bem acima dos {referencia} '
      'do costume.',
];

const List<String> _isolatedAnomalyTemplates = [
  'Um lançamento em {categoria} de {atual} fugiu do padrão — o habitual é '
      'cerca de {referencia}.',
  'Despesa atípica em {categoria}: {atual}, muito acima dos {referencia} do '
      'costume.',
  '{categoria} teve um lançamento fora do padrão: {atual} (normal: '
      '{referencia}).',
];

const List<String> _budgetTemplates = [
  'O orçamento {nome} está em {percentual}% ({gasto} de {limite}).',
  '{nome}: {gasto} usados de {limite} ({percentual}% do orçamento).',
  'Você já usou {percentual}% do orçamento {nome} ({gasto} de {limite}).',
];

const List<String> _recurrenceTemplates = [
  'Encontrei {n} lançamentos que parecem recorrentes em "{descricao}" '
      '({periodicidade}, {valor}).',
  '"{descricao}" parece uma recorrência {periodicidade}: {n} ocorrências, '
      'cerca de {valor}.',
  'Possível recorrência: "{descricao}", {periodicidade}, {n} vezes, em torno '
      'de {valor}.',
];

const List<String> _summaryTemplates = [
  'Neste período você recebeu {receita} e gastou {despesa}, com saldo de '
      '{saldo}.',
  'Resumo do período: entradas de {receita}, saídas de {despesa} e saldo de '
      '{saldo}.',
  'No período, a receita foi {receita}, a despesa {despesa} e o saldo '
      '{saldo}.',
];
