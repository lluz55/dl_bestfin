import 'package:flutter/material.dart';

class Breakpoints {
  Breakpoints._();

  /// Limites (largura **mínima** de cada classe de tamanho de janela do
  /// Material 3), não nomes de classes:
  ///
  /// | Classe    | Faixa          | Helper                       |
  /// |-----------|----------------|------------------------------|
  /// | compact   | `< 600`        | [isCompact]                  |
  /// | medium    | `600 – 839`    | [isMedium]                   |
  /// | expanded  | `840 – 1199`   | [isExpanded]                 |
  /// | large     | `>= 1200`      | [isLarge] (alias de isWide)  |
  ///
  /// Por isso [isExpanded] começa em [medium] (840), e não em [expanded].
  static const compact = 600.0;
  static const medium = 840.0;
  static const expanded = 1200.0;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < compact;

  static bool isMedium(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= compact && w < medium;
  }

  /// Janela `expanded` do M3: `>= 840` (não `>= 1200`).
  static bool isExpanded(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= medium;

  /// Janela `large` do M3: `>= 1200`. Mantido como [isWide] por compatibilidade.
  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expanded;

  /// Alias de [isWide] com o nome da classe de tamanho do Material 3.
  static bool isLarge(BuildContext context) => isWide(context);

  static int gridColumns(BuildContext context) {
    if (isExpanded(context)) return 12;
    if (isMedium(context)) return 8;
    return 4;
  }

  static double contentMaxWidth(BuildContext context) {
    if (isWide(context)) return 1400;
    if (isExpanded(context)) return 1100;
    if (isMedium(context)) return 800;
    return double.infinity;
  }
}
