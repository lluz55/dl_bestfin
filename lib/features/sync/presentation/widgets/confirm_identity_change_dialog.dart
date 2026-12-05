import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';

/// Pede confirmação explícita antes de trocar a identidade de sync.
///
/// Devolve `true` sem perguntar quando ainda não há identidade neste aparelho
/// (primeiro pareamento). Com uma identidade ativa, explica as consequências
/// da troca e só devolve `true` se o usuário confirmar.
Future<bool> confirmIdentityChange(BuildContext context, WidgetRef ref) async {
  final current = ref.read(nostrSyncServiceProvider).identity;
  if (current == null) return true;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => const ConfirmIdentityChangeDialog(),
  );
  return confirmed ?? false;
}

/// Diálogo de aviso da troca de identidade de sync (ver
/// [confirmIdentityChange]).
class ConfirmIdentityChangeDialog extends StatelessWidget {
  const ConfirmIdentityChangeDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: cs.error),
      title: const Text('Trocar a identidade de sincronização?'),
      content: const SingleChildScrollView(
        child: Text(
          'Este aparelho já sincroniza com uma identidade. Ao trocar:\n\n'
          '• ele deixa de receber e enviar mudanças dos aparelhos que usam a '
          'identidade atual;\n'
          '• os dados que já estão aqui continuam aqui e serão enviados para a '
          'nova identidade, misturando-se com os dados dela;\n'
          '• a chave atual é substituída neste aparelho — sem o backup dela '
          '(nsec1… ou as 24 palavras), não dá para voltar.\n\n'
          'Confira se você tem o backup da identidade atual antes de continuar.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Trocar identidade'),
        ),
      ],
    );
  }
}
