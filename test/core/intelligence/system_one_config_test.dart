import 'package:bestfin/core/intelligence/data/system_one_config.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('sem chave ou URL mantém recurso desabilitado', () {
    expect(SystemOneConfig.fromEnvironment({}), isNull);
  });

  test('toggle de ambiente desativa mesmo com chave presente', () {
    final config = SystemOneConfig.fromEnvironment({
      'BESTFIN_SYSTEM_ONE_ENABLED': '0',
      'TYPESAFE_API_KEY': 'key',
    });

    expect(config, isNull);
  });

  test('TYPESAFE_API_KEY seleciona Jev oficial', () async {
    final config = SystemOneConfig.fromEnvironment({'TYPESAFE_API_KEY': 'key'});

    expect(config, isNotNull);
    expect(config!.endpoint.toString(), SystemOneConfig.jevEndpoint);
    expect(config.model, SystemOneConfig.jevModel);
    expect(await config.apiKeyProvider?.call(), 'key');
  });

  test('endpoint e modelo customizados permitem backend local', () async {
    final config = SystemOneConfig.fromEnvironment({
      'BESTFIN_SYSTEM_ONE_URL': 'http://127.0.0.1:8000/v1/systemone',
      'BESTFIN_SYSTEM_ONE_MODEL': 'von-1.1.0',
      'BESTFIN_SYSTEM_ONE_API_KEY': 'local-key',
    });

    expect(config, isNotNull);
    expect(config!.endpoint.host, '127.0.0.1');
    expect(config.model, 'von-1.1.0');
    expect(await config.apiKeyProvider?.call(), 'local-key');
  });

  test('URL inválida mantém recurso desabilitado', () {
    expect(
      SystemOneConfig.fromEnvironment({'BESTFIN_SYSTEM_ONE_URL': 'sem-host'}),
      isNull,
    );
  });

  test('salva chave em secure storage e carrega em runtime', () async {
    await SystemOneConfig.saveRuntime(
      enabled: true,
      endpoint: SystemOneConfig.jevEndpoint,
      model: SystemOneConfig.jevModel,
      apiKey: 'runtime-key',
    );

    final config = await SystemOneConfig.fromRuntimeStorage();

    expect(config, isNotNull);
    expect(config!.endpoint.toString(), SystemOneConfig.jevEndpoint);
    expect(await config.apiKeyProvider?.call(), 'runtime-key');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(SystemOneConfig.endpointPreferenceKey),
      SystemOneConfig.jevEndpoint,
    );
    expect(prefs.getString(SystemOneConfig.apiKeyStorageKey), isNull);
  });

  test(
    'toggle runtime desligado preserva chave mas desabilita cliente',
    () async {
      await SystemOneConfig.saveRuntime(
        enabled: false,
        endpoint: SystemOneConfig.jevEndpoint,
        model: SystemOneConfig.jevModel,
        apiKey: 'runtime-key',
      );

      expect(await SystemOneConfig.fromRuntimeStorage(), isNull);
      const storage = FlutterSecureStorage();
      expect(
        await storage.read(key: SystemOneConfig.apiKeyStorageKey),
        'runtime-key',
      );
    },
  );

  test('clearRuntime remove configuração e credencial', () async {
    await SystemOneConfig.saveRuntime(
      enabled: true,
      endpoint: SystemOneConfig.jevEndpoint,
      model: SystemOneConfig.jevModel,
      apiKey: 'runtime-key',
    );

    await SystemOneConfig.clearRuntime();

    expect(await SystemOneConfig.fromRuntimeStorage(), isNull);
    const storage = FlutterSecureStorage();
    expect(await storage.read(key: SystemOneConfig.apiKeyStorageKey), isNull);
  });
}
