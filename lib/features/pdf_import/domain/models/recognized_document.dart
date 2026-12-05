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

  Map<String, dynamic> toJson() => {
    'text': text,
    'top': top,
    'left': left,
    'width': width,
    'height': height,
  };

  factory RecognizedLine.fromJson(Map<String, dynamic> json) {
    double number(String key) => (json[key] as num?)?.toDouble() ?? 0;
    return RecognizedLine(
      text: json['text'] as String? ?? '',
      top: number('top'),
      left: number('left'),
      width: number('width'),
      height: number('height'),
    );
  }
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

  /// Formato das fixtures do corpus de comprovantes (tarefa 82, §12) e da
  /// ferramenta de captura em modo debug.
  Map<String, dynamic> toJson() => {
    'lines': [for (final line in lines) line.toJson()],
  };

  factory RecognizedDocument.fromJson(Map<String, dynamic> json) {
    final raw = json['lines'];
    return RecognizedDocument(
      lines: [
        if (raw is List)
          for (final item in raw)
            if (item is Map<String, dynamic>) RecognizedLine.fromJson(item),
      ],
    );
  }
}
