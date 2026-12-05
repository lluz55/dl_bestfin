import 'package:shared_preferences/shared_preferences.dart';

/// Chave onde a lista de sugestões de recorrência dispensadas é persistida.
const String kDismissedRecurringSuggestionsKey =
    'dismissed_recurring_suggestions';

/// Dispensas de sugestões de recorrência persistidas em [SharedPreferences].
///
/// Camada pequena de propósito: guarda apenas uma preferência de UI (a lista de
/// chaves estáveis de `RecurringSuggestion.key`) e recebe o
/// [SharedPreferences] injetado, para ser testável sem tocar no disco.
class RecurringSuggestionDismissals {
  const RecurringSuggestionDismissals(this._prefs);

  final SharedPreferences _prefs;

  /// Chaves dispensadas, sem duplicatas.
  Set<String> get keys => {
    ...?_prefs.getStringList(kDismissedRecurringSuggestionsKey),
  };

  /// `true` quando [key] já foi dispensada.
  bool isDismissed(String key) => keys.contains(key);

  /// Marca [key] como dispensada. Idempotente; mantém a ordem estável.
  Future<void> dismiss(String key) async {
    final updated = {...keys, key}.toList()..sort();
    await _prefs.setStringList(kDismissedRecurringSuggestionsKey, updated);
  }
}
