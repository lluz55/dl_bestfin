import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTypography {
  /// Tema tipográfico (Inter). Construído uma única vez e reutilizado:
  /// `GoogleFonts.interTextTheme` recria 15 estilos e re-dispara o carregamento
  /// das fontes a cada chamada, e este getter é lido a cada build de tema.
  static final TextTheme textTheme = GoogleFonts.interTextTheme(
    const TextTheme(
      displayLarge: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -1.5),
      displayMedium: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.0,
      ),
      displaySmall: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineLarge: TextStyle(
        fontWeight: FontWeight.w700,
        letterSpacing: -1.5,
      ),
      headlineMedium: TextStyle(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
      ),
      headlineSmall: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.0),
      titleLarge: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      titleMedium: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      titleSmall: TextStyle(fontWeight: FontWeight.w500, letterSpacing: 0.1),
      labelLarge: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      labelMedium: TextStyle(fontWeight: FontWeight.w500, letterSpacing: 0.8),
      labelSmall: TextStyle(fontWeight: FontWeight.w500, letterSpacing: 0.8),
      bodyLarge: TextStyle(fontWeight: FontWeight.w400, letterSpacing: 0.15),
      bodyMedium: TextStyle(fontWeight: FontWeight.w400, letterSpacing: 0.25),
      bodySmall: TextStyle(fontWeight: FontWeight.w400, letterSpacing: 0.4),
    ),
  );

  /// Estilo monoespaçado (Fira Code) para valores e datas. Memoizado pelo mesmo
  /// motivo de [textTheme] — é lido em cada tile de lista.
  static final TextStyle monospace = GoogleFonts.firaCode(
    fontWeight: FontWeight.w500,
    letterSpacing: -0.5,
  );
}
