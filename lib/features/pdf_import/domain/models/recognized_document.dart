/// Uma linha de texto reconhecida, com a geometria em pixels da imagem de
/// entrada.
class RecognizedLine {
  const RecognizedLine({
    required this.text,
    required this.top,
    required this.left,
    required this.width,
    required this.height,
  });

  final String text;
  final double top;
  final double left;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
}

/// Resultado bruto do OCR, independente de motor.
///
/// As linhas chegam na ordem de leitura (cima→baixo, esquerda→direita). O
/// extrator de comprovantes depende dessa ordem e da geometria para casar
/// rótulos com valores.
class RecognizedDocument {
  const RecognizedDocument({required this.lines});

  final List<RecognizedLine> lines;

  String get fullText => lines.map((line) => line.text).join('\n');
}
