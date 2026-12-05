import 'package:flutter/material.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';
import 'package:bestfin/features/sync/presentation/widgets/confirm_identity_change_dialog.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mnemonicCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _mnemonicCtrl.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (!_formKey.currentState!.validate()) return;
    if (!await confirmIdentityChange(context, ref) || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref
          .read(nostrSyncServiceProvider)
          .importIdentity(_mnemonicCtrl.text.trim());
      if (mounted) context.pop();
    } catch (e) {
      setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlyError(Object e) {
    if (e is FormatException) {
      return 'Chave inválida. Verifique o nsec1… ou as 24 palavras e tente novamente.';
    }
    return 'Erro ao importar identidade. Tente novamente.';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: const AppPageAppBar(title: 'Importar identidade'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Icon(Icons.key_rounded, size: 64, color: cs.primary),
              const SizedBox(height: 16),
              Text(
                'BestFin Sync',
                textAlign: TextAlign.center,
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                'Insira seu nsec1… ou as 24 palavras para acessar sua identidade',
                textAlign: TextAlign.center,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 32),
              TextFormField(
                controller: _mnemonicCtrl,
                minLines: 4,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  labelText: 'Chave de recuperação (nsec1… ou 24 palavras)',
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(bottom: 56),
                    child: Icon(Icons.article_outlined),
                  ),
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                  hintText: 'palavra1 palavra2 palavra3 ...',
                ),
                validator: (v) {
                  final raw = v?.trim() ?? '';
                  if (raw.isEmpty) return 'Chave obrigatória';
                  if (!isIdentityToken(raw)) {
                    return 'Informe um nsec1… válido ou a frase de 24 palavras';
                  }
                  return null;
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: tt.bodySmall?.copyWith(color: cs.error),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 24),
              AppButton(
                label: 'Importar',
                expanded: true,
                loading: _loading,
                onPressed: _import,
              ),
              const SizedBox(height: 12),
              AppButton(
                label: 'Escanear QR de outro dispositivo',
                icon: Icons.qr_code_scanner_rounded,
                variant: AppButtonVariant.outlined,
                size: AppButtonSize.compact,
                expanded: true,
                onPressed: () => context.push('/sync/scan'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.push('/sync/register'),
                child: const Text('Criar nova identidade'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
