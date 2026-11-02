import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';

/// Compara valores inteiros opcionais mantendo nulos sempre no fim,
/// independentemente da direção escolhida.
int _compareNullableInt(int? a, int? b, int direction) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b) * direction;
}

int _compareNullableDate(DateTime? a, DateTime? b, int direction) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  final da = DateTime(a.year, a.month, a.day);
  final dbb = DateTime(b.year, b.month, b.day);
  return da.compareTo(dbb) * direction;
}

/// Retorna uma nova lista ordenada conforme [sort] e [descending].
///
/// Regras:
/// - prioridade: 1 primeiro, desempate por `sortOrder`, depois nome;
/// - data/valor: nulos vão sempre para o fim;
/// - valor: usa a média arredondada da faixa (`valueForSorting`).
List<PriorityModel> sortPriorities(
  List<PriorityModel> items,
  PrioritySort sort, {
  bool descending = false,
}) {
  final direction = descending ? -1 : 1;
  final sorted = List<PriorityModel>.from(items);

  sorted.sort((a, b) {
    int result;
    switch (sort) {
      case PrioritySort.priority:
        result = a.priority.compareTo(b.priority);
        if (result == 0) result = a.sortOrder.compareTo(b.sortOrder);
        if (result == 0)
          result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        break;
      case PrioritySort.targetDate:
        result = _compareNullableDate(a.targetDate, b.targetDate, direction);
        break;
      case PrioritySort.estimatedValue:
        result = _compareNullableInt(
          a.valueForSorting,
          b.valueForSorting,
          direction,
        );
        break;
    }
    return result;
  });

  return sorted;
}
