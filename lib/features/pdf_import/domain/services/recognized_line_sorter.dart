import 'dart:math' as math;

import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';

/// Ordena as linhas reconhecidas na ordem de leitura (cima→baixo, depois
/// esquerda→direita).
///
/// Duas linhas cujo `top` difere em até **meia altura de linha** são tratadas
/// como pertencentes à mesma linha visual e ordenadas por `left`. A ordenação
/// é estável: linhas com a mesma geometria preservam a ordem de entrada.
///
/// Função pura, sem dependência de motor de OCR — testável isoladamente.
List<RecognizedLine> sortRecognizedLines(List<RecognizedLine> lines) {
  if (lines.length < 2) {
    return List<RecognizedLine>.unmodifiable(lines);
  }

  final indexed = <_IndexedLine>[
    for (var index = 0; index < lines.length; index++)
      _IndexedLine(index: index, line: lines[index]),
  ];

  // Ordem total inicial por top; empates por left e, por fim, pela posição
  // original (estabilidade).
  indexed.sort(_compareByTop);

  final result = <RecognizedLine>[];
  var rowStart = 0;
  while (rowStart < indexed.length) {
    final rowTop = indexed[rowStart].line.top;
    var rowMaxHeight = indexed[rowStart].line.height;
    var rowEnd = rowStart + 1;

    // Agrupa as linhas cujo top está dentro da tolerância de meia altura.
    while (rowEnd < indexed.length) {
      final candidate = indexed[rowEnd].line;
      final tolerance = math.max(rowMaxHeight, candidate.height) / 2;
      if ((candidate.top - rowTop).abs() <= tolerance) {
        rowMaxHeight = math.max(rowMaxHeight, candidate.height);
        rowEnd++;
      } else {
        break;
      }
    }

    final row = indexed.sublist(rowStart, rowEnd)..sort(_compareByLeft);
    result.addAll(row.map((entry) => entry.line));
    rowStart = rowEnd;
  }

  return List<RecognizedLine>.unmodifiable(result);
}

int _compareByTop(_IndexedLine a, _IndexedLine b) {
  final byTop = a.line.top.compareTo(b.line.top);
  if (byTop != 0) {
    return byTop;
  }
  final byLeft = a.line.left.compareTo(b.line.left);
  if (byLeft != 0) {
    return byLeft;
  }
  return a.index.compareTo(b.index);
}

int _compareByLeft(_IndexedLine a, _IndexedLine b) {
  final byLeft = a.line.left.compareTo(b.line.left);
  if (byLeft != 0) {
    return byLeft;
  }
  final byTop = a.line.top.compareTo(b.line.top);
  if (byTop != 0) {
    return byTop;
  }
  return a.index.compareTo(b.index);
}

class _IndexedLine {
  const _IndexedLine({required this.index, required this.line});

  final int index;
  final RecognizedLine line;
}
