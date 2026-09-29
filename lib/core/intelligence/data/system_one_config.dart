import 'dart:io';

import 'package:bestfin/core/intelligence/data/http_system_one_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Configuração comum para Jev e backends locais/remotos compatíveis.
class SystemOneConfig {
  const SystemOneConfig({
    required this.endpoint,
    required this.model,
    this.apiKeyProvider,
  });

  static const jevEndpoint = 'https://api.typesafe.ai/v1/systemone';
  static const jevModel = 'jev-latest';
  static const enabledPreferenceKey = 'system_one_enabled';
  static const endpointPreferenceKey = 'system_one_endpoint';
  static const modelPreferenceKey = 'system_one_model';
  static const apiKeyStorageKey = 'system_one_api_key';

  final Uri endpoint;
  final String model;
  final SystemOneApiKeyProvider? apiKeyProvider;

  /// Cria configuração via ambiente. Sem `TYPESAFE_API_KEY` ou
  /// `BESTFIN_SYSTEM_ONE_URL`, o recurso permanece desabilitado.
  ///
  /// Variáveis:
  /// - `BESTFIN_SYSTEM_ONE_URL`: endpoint Jev-compatible customizado.
  /// - `BESTFIN_SYSTEM_ONE_MODEL`: modelo enviado no request.
  /// - `BESTFIN_SYSTEM_ONE_API_KEY`: bearer token do endpoint customizado.
  /// - `TYPESAFE_API_KEY`: habilita Jev oficial como padrão.
  static SystemOneConfig? fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final enabled = env['BESTFIN_SYSTEM_ONE_ENABLED']?.trim().toLowerCase();
    if (enabled == '0' || enabled == 'false' || enabled == 'off') return null;

    final customUrl = env['BESTFIN_SYSTEM_ONE_URL']?.trim();
    final typesafeKey = env['TYPESAFE_API_KEY']?.trim();
    final customKey = env['BESTFIN_SYSTEM_ONE_API_KEY']?.trim();

    if ((customUrl == null || customUrl.isEmpty) &&
        (typesafeKey == null || typesafeKey.isEmpty)) {
      return null;
    }

    final endpoint = Uri.tryParse(
      customUrl != null && customUrl.isNotEmpty ? customUrl : jevEndpoint,
    );
    if (endpoint == null || !endpoint.hasScheme || endpoint.host.isEmpty) {
      return null;
    }

    final configuredModel = env['BESTFIN_SYSTEM_ONE_MODEL']?.trim();
    final apiKey = customKey != null && customKey.isNotEmpty
        ? customKey
        : typesafeKey;
    return SystemOneConfig(
      endpoint: endpoint,
      model: configuredModel != null && configuredModel.isNotEmpty
          ? configuredModel
          : jevModel,
      apiKeyProvider: apiKey == null ? null : () async => apiKey,
    );
  }

  /// Carrega configuração inserida durante execução da GUI.
  /// Endpoint/modelo ficam em preferências; credencial fica no keyring.
  static Future<SystemOneConfig?> fromRuntimeStorage({
    SharedPreferences? preferences,
    FlutterSecureStorage secureStorage = const FlutterSecureStorage(),
  }) async {
    final prefs = preferences ?? await SharedPreferences.getInstance();
    if (!(prefs.getBool(enabledPreferenceKey) ?? false)) return null;

    final endpointValue = prefs.getString(endpointPreferenceKey)?.trim();
    final modelValue = prefs.getString(modelPreferenceKey)?.trim();
    final endpoint = Uri.tryParse(
      endpointValue == null || endpointValue.isEmpty
          ? jevEndpoint
          : endpointValue,
    );
    if (endpoint == null || !endpoint.hasScheme || endpoint.host.isEmpty) {
      return null;
    }
    final hasKey = await secureStorage.containsKey(key: apiKeyStorageKey);
    final isCustom = endpoint.toString() != jevEndpoint;
    if (!hasKey && !isCustom) return null;

    return SystemOneConfig(
      endpoint: endpoint,
      model: modelValue == null || modelValue.isEmpty ? jevModel : modelValue,
      apiKeyProvider: () => secureStorage.read(key: apiKeyStorageKey),
    );
  }

  static Future<void> saveRuntime({
    required bool enabled,
    required String endpoint,
    required String model,
    required String? apiKey,
    SharedPreferences? preferences,
    FlutterSecureStorage secureStorage = const FlutterSecureStorage(),
  }) async {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('Endpoint System One inválido.');
    }
    final prefs = preferences ?? await SharedPreferences.getInstance();
    await prefs.setBool(enabledPreferenceKey, enabled);
    await prefs.setString(endpointPreferenceKey, uri.toString());
    await prefs.setString(modelPreferenceKey, model.trim());
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      await secureStorage.write(key: apiKeyStorageKey, value: apiKey.trim());
    }
  }

  static Future<void> clearRuntime({
    SharedPreferences? preferences,
    FlutterSecureStorage secureStorage = const FlutterSecureStorage(),
  }) async {
    final prefs = preferences ?? await SharedPreferences.getInstance();
    await prefs.remove(enabledPreferenceKey);
    await prefs.remove(endpointPreferenceKey);
    await prefs.remove(modelPreferenceKey);
    await secureStorage.delete(key: apiKeyStorageKey);
  }

  HttpSystemOneClient createClient({
    Duration timeout = const Duration(seconds: 5),
  }) => HttpSystemOneClient(
    endpoint: endpoint,
    apiKeyProvider: apiKeyProvider,
    timeout: timeout,
  );
}
