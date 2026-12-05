import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_possible_duplicates.dart';

/// Aviso **não bloqueante** de possível duplicata ao salvar um lançamento.
///
/// Devolve `true` quando o usuário confirma "Salvar mesmo assim" e `false`
/// quando cancela. Não grava nada: quem chama decide o que fazer com a resposta.
Future<bool> confirmPossibleDuplicate(
  BuildContext context,
  PossibleDuplicate duplicate,
) async {
  final existing = duplicate.transaction;
  final date = DateFormat('dd/MM').format(existing.date);
  final description = existing.description.trim().isEmpty
      ? 'lançamento sem descrição'
      : existing.description.trim();

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Possível duplicata'),
      content: Text(
        'Parece igual a "$description" de $date — salvar mesmo assim?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        AppButton(
          label: 'Salvar mesmo assim',
          size: AppButtonSize.compact,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    ),
  );

  return confirmed ?? false;
}
