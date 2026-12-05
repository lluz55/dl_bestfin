import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/entry.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/find_possible_duplicates.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Consulta reutilizável de possíveis duplicatas sobre o histórico carregado.
///
/// O formulário de lançamento e o "Lançamento Rápido" usam [first] para o aviso
/// não bloqueante ao salvar. A importação de comprovantes (tarefa 82, §7) pode
/// reutilizar a mesma consulta para o caso sem `receiptId`: monte o candidato
/// com [duplicateCandidate] e chame [call]/[first] antes de gravar.
class PossibleDuplicatesLookup {
  const PossibleDuplicatesLookup(this._history);

  final List<TransactionModel> _history;

  /// Todas as duplicatas possíveis de [candidate], das mais recentes para as
  /// mais antigas (ordem do caso de uso).
  List<PossibleDuplicate> call(TransactionModel candidate) =>
      findPossibleDuplicates(candidate, _history);

  /// A duplicata mais próxima de agora, ou `null`.
  PossibleDuplicate? first(TransactionModel candidate) {
    final matches = findPossibleDuplicates(candidate, _history);
    return matches.isEmpty ? null : matches.first;
  }
}

/// Histórico observado para a checagem de duplicatas.
///
/// Só leitura: quando o histórico ainda não chegou, a consulta devolve vazio e
/// o salvamento segue normalmente — o aviso nunca bloqueia.
final possibleDuplicatesLookupProvider = Provider<PossibleDuplicatesLookup>((
  ref,
) {
  final history =
      ref.watch(allTransactionsStreamProvider).value ??
      const <TransactionModel>[];
  return PossibleDuplicatesLookup(history);
});

/// Monta o candidato de duplicata de um lançamento que ainda não foi gravado.
///
/// [id] vazio identifica um lançamento novo; em edição, informe o id do próprio
/// lançamento para ele não aparecer como duplicata de si mesmo. A conta é
/// passada em [accountId] porque [TransactionModel.accountId] é derivado das
/// entries.
TransactionModel duplicateCandidate({
  String id = '',
  required DateTime date,
  required String description,
  required TransactionType type,
  required int amountInCents,
  required String accountId,
  String? entityId,
  String? categoryId,
}) {
  return TransactionModel(
    id: id,
    date: date,
    description: description,
    type: type,
    categoryId: categoryId,
    entityId: entityId,
    isCompleted: true,
    isConfirmed: true,
    createdAt: date,
    updatedAt: date,
    entries: [
      EntryModel(
        id: '${id.isEmpty ? 'candidate' : id}-entry',
        transactionId: id,
        accountId: accountId,
        amount: amountInCents,
        type: 'debit',
        createdAt: date,
      ),
    ],
  );
}
