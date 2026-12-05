/// Dobra de texto para comparações tolerantes: minúsculas e sem os
/// diacríticos comuns do português. Função pura, usada pela busca, pelas
/// regras de categorização e pela deduplicação de importações.
const Map<String, String> kDiacriticFoldMap = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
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
};

/// Minúsculas + sem acento. Não remove pontuação nem espaços.
String foldText(String value) {
  final lower = value.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(kDiacriticFoldMap[char] ?? char);
  }
  return buffer.toString();
}

/// [foldText] + espaços colapsados e aparados — chave de comparação estável
/// para descrições de extrato.
String foldAndCollapse(String value) {
  return foldText(value).replaceAll(RegExp(r'\s+'), ' ').trim();
}
