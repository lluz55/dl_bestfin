import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persistência (em `shared_preferences`) dos filtros da lista de transações:
/// o último conjunto usado e os "filtros salvos" nomeados. Trabalha só com
/// mapas JSON — a conversão para o modelo de filtros fica na apresentação.
///
/// Só preferências de interface (ids e datas de filtro), nada sensível. Toda
/// falha de leitura/gravação é silenciosa: filtro lembrado é conveniência.
class TransactionFiltersStorage {
  const TransactionFiltersStorage();

  static const _lastKey = 'transactions_filters_last_v1';
  static const _savedKey = 'transactions_filters_saved_v1';

  /// Limite de filtros salvos — evita crescer sem controle.
  static const int maxSaved = 30;

  Future<Map<String, dynamic>?> loadLast() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLast(Map<String, dynamic>? filters) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (filters == null) {
        await prefs.remove(_lastKey);
      } else {
        await prefs.setString(_lastKey, jsonEncode(filters));
      }
    } catch (_) {
      // Preferência opcional — ignora falha de gravação.
    }
  }

  Future<List<Map<String, dynamic>>> loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map<String, dynamic>) item,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSaved(List<Map<String, dynamic>> saved) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_savedKey, jsonEncode(saved));
    } catch (_) {
      // Preferência opcional — ignora falha de gravação.
    }
  }
}
