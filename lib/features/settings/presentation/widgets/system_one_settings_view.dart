import 'package:bestfin/core/intelligence/data/system_one_config.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SystemOneSettingsView extends StatefulWidget {
  const SystemOneSettingsView({super.key});

  @override
  State<SystemOneSettingsView> createState() => _SystemOneSettingsViewState();
}

class _SystemOneSettingsViewState extends State<SystemOneSettingsView> {
  static const _storage = FlutterSecureStorage();

  final _endpointController = TextEditingController();
  final _modelController = TextEditingController();
  final _apiKeyController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _enabled = false;
  bool _hasStoredKey = false;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _modelController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final hasKey = await _storage.containsKey(
      key: SystemOneConfig.apiKeyStorageKey,
    );
    final enabled =
        prefs.getBool(SystemOneConfig.enabledPreferenceKey) ?? false;
    if (!mounted) return;
    _endpointController.text =
        prefs.getString(SystemOneConfig.endpointPreferenceKey) ??
        SystemOneConfig.jevEndpoint;
    _modelController.text =
        prefs.getString(SystemOneConfig.modelPreferenceKey) ??
        SystemOneConfig.jevModel;
    setState(() {
      _enabled = enabled;
      _hasStoredKey = hasKey;
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await SystemOneConfig.saveRuntime(
        enabled: _enabled,
        endpoint: _endpointController.text,
        model: _modelController.text,
        apiKey: _apiKeyController.text,
      );
      if (!mounted) return;
      setState(() {
        if (_apiKeyController.text.trim().isNotEmpty) _hasStoredKey = true;
        _apiKeyController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configuração de IA salva.')),
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    await SystemOneConfig.clearRuntime();
    if (!mounted) return;
    _endpointController.text = SystemOneConfig.jevEndpoint;
    _modelController.text = SystemOneConfig.jevModel;
    _apiKeyController.clear();
    setState(() => _hasStoredKey = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Credencial de IA removida.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Decisões por IA',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Jev ou outro backend compatível com /v1/systemone.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Usar decisões por IA'),
            subtitle: Text(
              _enabled
                  ? 'Ativado para novos lançamentos'
                  : 'Desativado; parser local continua ativo',
            ),
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _endpointController,
            enabled: _enabled,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Endpoint',
              hintText: SystemOneConfig.jevEndpoint,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _modelController,
            enabled: _enabled,
            decoration: const InputDecoration(
              labelText: 'Modelo',
              hintText: SystemOneConfig.jevModel,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _apiKeyController,
            enabled: _enabled,
            obscureText: _obscureKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: _hasStoredKey
                  ? 'Nova chave de API (opcional)'
                  : 'Chave de API',
              helperText: _hasStoredKey
                  ? 'Chave atual protegida no armazenamento seguro.'
                  : 'Informe em tempo de execução. Nunca entra no binário.',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              AppButton(
                label: _saving ? 'Salvando...' : 'Salvar',
                onPressed: _saving ? null : _save,
              ),
              if (_hasStoredKey)
                AppButton(
                  label: 'Remover credencial',
                  variant: AppButtonVariant.destructiveOutlined,
                  onPressed: _clear,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Backend remoto recebe a frase usada no lançamento. Use somente '
            'serviço confiável. Backend local pode funcionar sem chave.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
