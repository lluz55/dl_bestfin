import 'package:bestfin/features/transactions/domain/usecases/find_similar_entities.dart';
import 'package:flutter/material.dart';

/// Pergunta ao usuário se ele quer usar o favorecido já cadastrado em vez de
/// criar um novo com nome parecido.
///
/// Segue o padrão de confirmação do app (`AlertDialog` com `TextButton` e
/// `FilledButton`). Devolve `true` somente quando o usuário aceita a entidade
/// existente; fechar o diálogo (toque fora ou voltar) equivale a "criar novo",
/// então a criação nunca fica bloqueada.
Future<bool> showSimilarEntityPrompt(
  BuildContext context,
  EntityRef candidate,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Favorecido já cadastrado'),
      content: Text('Usar "${candidate.name}" (já cadastrado)?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Criar novo mesmo assim'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Usar existente'),
        ),
      ],
    ),
  );
  return accepted ?? false;
}
