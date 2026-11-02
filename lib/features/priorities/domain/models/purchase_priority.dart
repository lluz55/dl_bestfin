import 'package:bestfin/core/database/app_database.dart' as db;

/// Horizonte de planejamento da compra.
enum PriorityHorizon {
  short('short', 'Curto prazo', 'Até 3 meses'),
  medium('medium', 'Médio prazo', '3 a 12 meses'),
  long('long', 'Longo prazo', 'Mais de 12 meses');

  const PriorityHorizon(this.value, this.label, this.description);

  final String value;
  final String label;
  final String description;

  static PriorityHorizon fromString(String? value) {
    return PriorityHorizon.values.firstWhere(
      (h) => h.value == value,
      orElse: () => PriorityHorizon.medium,
    );
  }
}

enum PriorityStatus {
  planned('planned', 'Planejada'),
  purchased('purchased', 'Comprada'),
  archived('archived', 'Arquivada');

  const PriorityStatus(this.value, this.label);

  final String value;
  final String label;

  static PriorityStatus fromString(String? value) {
    return PriorityStatus.values.firstWhere(
      (s) => s.value == value,
      orElse: () => PriorityStatus.planned,
    );
  }
}

/// Ordenações disponíveis na lista.
enum PrioritySort {
  priority('priority', 'Prioridade'),
  targetDate('target_date', 'Data estimada'),
  estimatedValue('estimated_value', 'Valor estimado');

  const PrioritySort(this.value, this.label);

  final String value;
  final String label;

  static PrioritySort fromString(String? value) {
    return PrioritySort.values.firstWhere(
      (s) => s.value == value,
      orElse: () => PrioritySort.priority,
    );
  }
}

class PriorityModel {
  final String id;
  final String name;
  final String? notes;
  final int? estimatedMinInCents;
  final int? estimatedMaxInCents;
  final PriorityHorizon horizon;
  final int priority;
  final int sortOrder;
  final DateTime? targetDate;
  final PriorityStatus status;
  final String? accountId;
  final String? color;
  final String? icon;
  final int? reminderLeadTimeMinutes;
  final List<String> categoryIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PriorityModel({
    required this.id,
    required this.name,
    this.notes,
    this.estimatedMinInCents,
    this.estimatedMaxInCents,
    this.horizon = PriorityHorizon.medium,
    this.priority = 3,
    this.sortOrder = 0,
    this.targetDate,
    this.status = PriorityStatus.planned,
    this.accountId,
    this.color,
    this.icon,
    this.reminderLeadTimeMinutes,
    this.categoryIds = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  factory PriorityModel.fromDb(
    db.PurchasePriority row, {
    List<String> categoryIds = const [],
  }) {
    return PriorityModel(
      id: row.id,
      name: row.name,
      notes: row.notes,
      estimatedMinInCents: row.estimatedMin,
      estimatedMaxInCents: row.estimatedMax,
      horizon: PriorityHorizon.fromString(row.horizon),
      priority: row.priority,
      sortOrder: row.sortOrder,
      targetDate: row.targetDate,
      status: PriorityStatus.fromString(row.status),
      accountId: row.accountId,
      color: row.color,
      icon: row.icon,
      reminderLeadTimeMinutes: row.reminderLeadTimeMinutes,
      categoryIds: categoryIds,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  // ── Computed ───────────────────────────────────────────────────────────────

  bool get hasEstimatedValue =>
      estimatedMinInCents != null || estimatedMaxInCents != null;

  /// Valor único usado para ordenar e pré-preencher a compra.
  /// Faixa completa → média arredondada; apenas um lado → esse valor.
  int? get estimatedMidpointInCents {
    final min = estimatedMinInCents;
    final max = estimatedMaxInCents;
    if (min == null && max == null) return null;
    if (min == null) return max;
    if (max == null) return min;
    return ((min + max) / 2).round();
  }

  int? get valueForSorting => estimatedMidpointInCents;

  bool get isPlanned => status == PriorityStatus.planned;

  int? daysUntilTarget({DateTime? now}) {
    final target = targetDate;
    if (target == null) return null;
    final today = _dateOnly(now ?? DateTime.now());
    return _dateOnly(target).difference(today).inDays;
  }

  bool isOverdue({DateTime? now}) {
    if (!isPlanned) return false;
    final days = daysUntilTarget(now: now);
    return days != null && days < 0;
  }

  /// Sugestão de horizonte a partir da data escolhida (o usuário pode
  /// sobrescrever manualmente no formulário).
  static PriorityHorizon suggestHorizon(DateTime targetDate, {DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    final target = _dateOnly(targetDate);
    final months =
        (target.year - today.year) * 12 + (target.month - today.month);
    if (months <= 3) return PriorityHorizon.short;
    if (months <= 12) return PriorityHorizon.medium;
    return PriorityHorizon.long;
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
