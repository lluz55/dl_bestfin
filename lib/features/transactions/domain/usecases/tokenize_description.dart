/// Palavras vazias ignoradas na tokenização — não carregam sinal de categoria.
const Set<String> _stopwords = {
  'de',
  'da',
  'do',
  'em',
  'no',
  'na',
  'para',
  'com',
  'e',
  'a',
  'o',
  'pix',
  'ted',
  'pagamento',
  'compra',
  'ltda',
  'sa',
  'me',
  'eireli',
};

/// Converte uma descrição de lançamento em tokens normalizados.
///
/// Regras (determinísticas, sem Flutter/I/O):
///  1. minúsculas;
///  2. acentos removidos (`Farmácia` → `farmacia`);
///  3. separação por qualquer caractere não alfanumérico;
///  4. tokens só de dígitos são descartados (`1234`);
///  5. tokens com menos de 2 caracteres são descartados (`x`);
///  6. palavras vazias da lista acima são descartadas;
///  7. tokens mistos perdem os dígitos (`trip1234` → `trip`).
///
/// A ordem e as repetições são preservadas: a saída serve tanto para o
/// classificador de categoria (item A) quanto para a normalização de
/// favorecidos (item B).
List<String> tokenizeDescription(String description) {
  final normalized = _stripDiacritics(description.toLowerCase());
  final tokens = <String>[];

  for (final raw in normalized.split(_tokenSeparators)) {
    if (raw.isEmpty) continue;

    // Token misto: mantém apenas as letras ("nubank123" → "nubank").
    final token = raw.replaceAll(_digits, '');
    if (token.isEmpty) continue;
    if (token.length < 2) continue;
    if (_stopwords.contains(token)) continue;

    tokens.add(token);
  }

  return tokens;
}

/// Separadores de token — compilados uma vez: a função é chamada para cada
/// lançamento do histórico.
final RegExp _tokenSeparators = RegExp('[^a-z0-9]+');

/// Dígitos removidos de tokens mistos.
final RegExp _digits = RegExp('[0-9]');

/// Remove os diacríticos mais comuns do português, mantendo o texto em ASCII.
String _stripDiacritics(String value) {
  const replacements = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
    'ý': 'y',
    'ÿ': 'y',
  };

  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(replacements[char] ?? char);
  }
  return buffer.toString();
}
