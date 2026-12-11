import 'package:bestfin/core/utils/text_fold.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/categorization_rules/domain/usecases/apply_categorization_rules.dart';

/// Uma descrição já categorizada no histórico, agregada por
/// (descrição, categoria, tipo): quantas vezes o usuário usou esse par.
class CategorizedDescription {
  const CategorizedDescription({
    required this.description,
    required this.categoryId,
    required this.type,
    required this.count,
  });

  final String description;
  final String categoryId;
  final String type;
  final int count;
}

/// Sugestão de nova regra de categorização derivada do histórico.
class RuleSuggestion {
  const RuleSuggestion({
    required this.pattern,
    required this.categoryId,
    required this.type,
    required this.count,
  });

  /// Padrão (`contains`) proposto: a descrição normalizada, sem números.
  final String pattern;
  final String categoryId;
  final String type;

  /// Quantas transações do histórico casam com o padrão nessa categoria.
  final int count;
}

final _digits = RegExp(r'[0-9]+');
final _nonWord = RegExp(r'[^a-z0-9 ]+');
final _spaces = RegExp(r'\s+');

/// Chave estável de uma descrição de extrato: minúsculas, sem acento, sem
/// números (parcelas, códigos, datas) e sem pontuação.
String descriptionKey(String description) => foldAndCollapse(description)
    .replaceAll(_digits, ' ')
    .replaceAll(_nonWord, ' ')
    .replaceAll(_spaces, ' ')
    .trim();

/// Palavras significativas (3+ letras) de uma descrição.
Set<String> descriptionTokens(String description) => {
  for (final t in descriptionKey(description).split(' '))
    if (t.length >= 3) t,
};

/// Categorias mais prováveis para [description], pelo histórico: descrições
/// iguais (pela [descriptionKey]) pesam mais; as que só compartilham palavras
/// pesam pela fração de palavras em comum. Função pura; ordem decrescente de
/// pontuação, no máximo [limit] ids.
List<String> suggestCategoryIds(
  List<CategorizedDescription> history, {
  required String description,
  required String type,
  Set<String>? allowedCategoryIds,
  int limit = 3,
}) {
  final key = descriptionKey(description);
  final tokens = descriptionTokens(description);
  if (key.isEmpty || tokens.isEmpty) return const [];

  final scores = <String, double>{};
  for (final h in history) {
    if (h.type != type) continue;
    if (allowedCategoryIds != null &&
        !allowedCategoryIds.contains(h.categoryId)) {
      continue;
    }
    final double score;
    final hKey = descriptionKey(h.description);
    if (hKey == key) {
      score = 10.0 * h.count;
    } else {
      final hTokens = descriptionTokens(h.description);
      if (hTokens.isEmpty) continue;
      // Prefixo cobre a digitação em andamento ("merc" → "mercado").
      final shared = tokens
          .where((t) => hTokens.any((ht) => ht == t || ht.startsWith(t)))
          .length;
      if (shared == 0) continue;
      score = (shared / tokens.length) * h.count;
    }
    scores.update(h.categoryId, (v) => v + score, ifAbsent: () => score);
  }

  final ordered = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [for (final e in ordered.take(limit)) e.key];
}

/// Regras sugeridas: descrições (pela [descriptionKey]) que se repetem pelo
/// menos [minCount] vezes e caem quase sempre ([minShare]) na mesma
/// categoria, e que nenhuma regra existente já cobre. Ordenadas por volume.
List<RuleSuggestion> suggestRules(
  List<CategorizedDescription> history,
  List<CategorizationRule> rules, {
  Set<String>? allowedCategoryIds,
  int minCount = 3,
  double minShare = 0.8,
  int limit = 10,
}) {
  // (tipo|chave) → categoria → contagem; guarda uma descrição de exemplo.
  final groups = <String, Map<String, int>>{};
  final samples = <String, String>{};
  for (final h in history) {
    final key = descriptionKey(h.description);
    if (key.length < 3) continue;
    final g = '${h.type}|$key';
    samples.putIfAbsent(g, () => h.description);
    final byCat = groups.putIfAbsent(g, () => {});
    byCat.update(h.categoryId, (v) => v + h.count, ifAbsent: () => h.count);
  }

  final out = <RuleSuggestion>[];
  groups.forEach((g, byCat) {
    final total = byCat.values.fold<int>(0, (a, b) => a + b);
    if (total < minCount) return;
    final top = byCat.entries.reduce((a, b) => a.value >= b.value ? a : b);
    if (top.value / total < minShare) return;
    if (allowedCategoryIds != null && !allowedCategoryIds.contains(top.key)) {
      return;
    }
    final sep = g.indexOf('|');
    final type = g.substring(0, sep);
    final sample = samples[g]!;
    // A regra `contains` compara com o texto dobrado *com* pontuação: corta
    // a chave até o maior prefixo de palavras que aparece literalmente.
    final foldedSample = foldAndCollapse(sample);
    final words = g.substring(sep + 1).split(' ');
    while (words.isNotEmpty && !foldedSample.contains(words.join(' '))) {
      words.removeLast();
    }
    final pattern = words.join(' ');
    if (pattern.length < 3) return;
    final covered = rules.any(
      (r) => ruleMatches(r, description: sample, type: type),
    );
    if (covered) return;
    out.add(
      RuleSuggestion(
        pattern: pattern,
        categoryId: top.key,
        type: type,
        count: top.value,
      ),
    );
  });

  out.sort((a, b) => b.count.compareTo(a.count));
  return out.take(limit).toList();
}
