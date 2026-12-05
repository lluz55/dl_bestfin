import 'package:bestfin/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppTheme.build (cache por ColorScheme)', () {
    test('o mesmo esquema devolve a mesma instância', () {
      expect(identical(AppTheme.light, AppTheme.light), isTrue);
      expect(identical(AppTheme.dark, AppTheme.dark), isTrue);
      expect(identical(AppTheme.light, AppTheme.dark), isFalse);
    });

    test('esquemas iguais por valor reaproveitam o tema', () {
      final a = ColorScheme.fromSeed(seedColor: const Color(0xFF00AA88));
      final b = ColorScheme.fromSeed(seedColor: const Color(0xFF00AA88));
      expect(identical(AppTheme.build(a), AppTheme.build(b)), isTrue);
    });

    test('o cache é limitado: o esquema mais antigo é remontado', () {
      final first = ColorScheme.fromSeed(seedColor: const Color(0xFF112233));
      final firstTheme = AppTheme.build(first);
      for (var i = 0; i < 4; i++) {
        AppTheme.build(
          ColorScheme.fromSeed(seedColor: Color(0xFF400000 + i * 0x1100)),
        );
      }
      final rebuilt = AppTheme.build(first);
      expect(identical(rebuilt, firstTheme), isFalse);
      expect(rebuilt.colorScheme, first);
    });
  });
}
