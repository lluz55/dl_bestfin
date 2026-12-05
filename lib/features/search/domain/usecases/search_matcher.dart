import 'package:bestfin/core/utils/text_fold.dart';

/// `true` quando **todos** os termos de [query] aparecem em algum dos
/// [haystacks], sem diferenciar maiúsculas nem acentos. Consulta vazia casa
/// com tudo. Função pura usada pela busca global para contas, categorias,
/// cartões e telas do app.
bool searchMatches(String query, Iterable<String?> haystacks) {
  final terms = foldAndCollapse(query).split(' ').where((t) => t.isNotEmpty);
  if (terms.isEmpty) return true;
  final folded = [
    for (final text in haystacks)
      if (text != null && text.isNotEmpty) foldText(text),
  ];
  if (folded.isEmpty) return false;
  for (final term in terms) {
    if (!folded.any((text) => text.contains(term))) return false;
  }
  return true;
}

/// Ordena [items] deixando primeiro os que **começam** com a consulta.
List<T> rankByPrefix<T>(
  String query,
  Iterable<T> items,
  String Function(T) label,
) {
  final folded = foldAndCollapse(query);
  final list = items.toList();
  if (folded.isEmpty) return list;
  final starts = <T>[];
  final rest = <T>[];
  for (final item in list) {
    (foldText(label(item)).startsWith(folded) ? starts : rest).add(item);
  }
  return [...starts, ...rest];
}
