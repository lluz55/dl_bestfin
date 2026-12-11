import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _keyThemeMode = 'theme_mode';
const _keyDynamicColor = 'dynamic_color';
const _keyTextScale = 'text_scale';

/// Escalas de texto oferecidas nas Configurações › Aparência.
///
/// O valor é um **multiplicador** aplicado por cima da escala do sistema
/// (ver `effectiveTextScaler` em `main.dart`) — quem já usa fonte ampliada no
/// aparelho continua com o ganho dela.
enum AppTextScale {
  small(0.9, 'Pequeno'),
  normal(1.0, 'Padrão'),
  large(1.15, 'Grande'),
  extraLarge(1.3, 'Maior');

  const AppTextScale(this.factor, this.label);

  final double factor;
  final String label;

  static AppTextScale fromFactor(double factor) {
    return AppTextScale.values.firstWhere(
      (s) => (s.factor - factor).abs() < 0.01,
      orElse: () => AppTextScale.normal,
    );
  }
}

class ThemeState {
  const ThemeState({
    this.mode = ThemeMode.system,
    this.useDynamicColor = false,
    this.textScale = AppTextScale.normal,
  });

  final ThemeMode mode;
  final bool useDynamicColor;
  final AppTextScale textScale;

  ThemeState copyWith({
    ThemeMode? mode,
    bool? useDynamicColor,
    AppTextScale? textScale,
  }) {
    return ThemeState(
      mode: mode ?? this.mode,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      textScale: textScale ?? this.textScale,
    );
  }
}

class ThemeNotifier extends Notifier<ThemeState> {
  @override
  ThemeState build() {
    _load();
    return const ThemeState();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final modeIndex = prefs.getInt(_keyThemeMode) ?? ThemeMode.system.index;
    final dynamic_ = prefs.getBool(_keyDynamicColor) ?? false;
    final scaleFactor = prefs.getDouble(_keyTextScale) ?? 1.0;
    state = ThemeState(
      mode: ThemeMode.values[modeIndex],
      useDynamicColor: dynamic_,
      textScale: AppTextScale.fromFactor(scaleFactor),
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    state = state.copyWith(mode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyThemeMode, mode.index);
  }

  Future<void> setDynamicColor(bool value) async {
    state = state.copyWith(useDynamicColor: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDynamicColor, value);
  }

  Future<void> setTextScale(AppTextScale scale) async {
    state = state.copyWith(textScale: scale);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyTextScale, scale.factor);
  }
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeState>(
  ThemeNotifier.new,
);

/// Escala de texto efetiva: a escolha do usuário ([userScale]) multiplica a
/// escala do sistema, em vez de substituí-la — quem já amplia a fonte no
/// aparelho continua com o ganho dela.
///
/// O resultado é limitado a `0.8–2.5` para não quebrar layouts. A escala do
/// sistema é amostrada em `1.0` (fator de referência) e recriada como linear:
/// perde-se a não-linearidade de `TextScaler` em tamanhos extremos, mas o
/// ganho do usuário é aplicado de forma previsível.
TextScaler effectiveTextScaler({
  required TextScaler system,
  required double userScale,
}) {
  if (userScale == 1.0) return system;
  final factor = (system.scale(1.0) * userScale).clamp(0.8, 2.5);
  return TextScaler.linear(factor);
}
