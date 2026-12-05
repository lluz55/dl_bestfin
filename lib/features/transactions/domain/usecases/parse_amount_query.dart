/// Interpreta o texto de busca como valor monetário e devolve os candidatos
/// em centavos — vazio quando o texto não é numérico.
///
/// - `45,90` / `45.90` / `R$ 45,90` → `{4590}`
/// - `1.234,56` → `{123456}`; `1.234` (milhar) → `{123400}`
/// - `4590` (só dígitos) → `{459000, 4590}`: tanto R$ 4.590,00 quanto
///   R$ 45,90 digitado sem vírgula.
///
/// Função pura. Valores acima de 12 dígitos são ignorados.
Set<int> amountSearchCandidates(String query) {
  var text = query.trim();
  if (text.isEmpty) return const {};
  text = text.replaceAll(RegExp(r'^R\$\s*', caseSensitive: false), '');
  text = text.replaceAll(RegExp(r'^[-+]\s*'), '').replaceAll(' ', '');
  if (text.isEmpty || text.length > 16) return const {};

  // Só dígitos: reais inteiros ou centavos digitados sem separador.
  if (RegExp(r'^\d+$').hasMatch(text)) {
    if (text.length > 12) return const {};
    final value = int.parse(text);
    if (value == 0) return const {};
    return {value * 100, value};
  }

  // Milhar com ponto e centavos opcionais com vírgula: 1.234 / 1.234,5 / 1.234,56
  final brazilian = RegExp(r'^(\d{1,3}(?:\.\d{3})+)(?:,(\d{1,2}))?$');
  final brMatch = brazilian.firstMatch(text);
  if (brMatch != null) {
    final whole = int.parse(brMatch.group(1)!.replaceAll('.', ''));
    return {whole * 100 + _fraction(brMatch.group(2))};
  }

  // Decimal simples com vírgula ou ponto: 45,9 / 45,90 / 45.90
  final decimal = RegExp(r'^(\d{1,12})[.,](\d{1,2})$').firstMatch(text);
  if (decimal != null) {
    final whole = int.parse(decimal.group(1)!);
    return {whole * 100 + _fraction(decimal.group(2))};
  }

  return const {};
}

int _fraction(String? digits) {
  if (digits == null || digits.isEmpty) return 0;
  return digits.length == 1 ? int.parse(digits) * 10 : int.parse(digits);
}
