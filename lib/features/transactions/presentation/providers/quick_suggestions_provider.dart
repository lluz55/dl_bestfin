import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/features/transactions/domain/models/quick_suggestion.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/category_token_model.dart';
import 'package:bestfin/features/transactions/domain/usecases/get_quick_suggestions.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';

/// Sugestões de "Lançamento Rápido" para um tipo de transação, ranqueadas pelo
/// recomendador estatístico ([rankQuickSuggestions]) a partir do histórico
/// recente. Recalcula automaticamente quando novas transações são criadas.
final quickSuggestionsProvider =
    StreamProvider.family<List<QuickSuggestion>, TransactionType>((ref, type) {
      final getTransactions = ref.watch(getTransactionsProvider);
      final since = DateTime.now().subtract(const Duration(days: 180));

      return getTransactions(type: type.name, startDate: since).map((txs) {
        return rankQuickSuggestions(txs, now: DateTime.now(), typeFilter: type);
      });
    });

/// Histórico recente (180 dias) de um tipo de transação. É a base para prever a
/// categoria provável ([predictCategory]) enquanto o usuário preenche o
/// "Lançamento Rápido" — separado de [quickSuggestionsProvider] porque a previsão
/// precisa do histórico bruto (todas as categorias), não dos grupos ranqueados.
final categoryPredictionHistoryProvider =
    StreamProvider.family<List<TransactionModel>, TransactionType>((ref, type) {
      final getTransactions = ref.watch(getTransactionsProvider);
      final since = DateTime.now().subtract(const Duration(days: 180));
      return getTransactions(type: type.name, startDate: since);
    });

/// Modelo de palavras (Naive Bayes sobre os tokens da descrição) treinado uma
/// vez por alteração do histórico — não a cada tecla do "Lançamento Rápido".
///
/// O [FutureProvider] observa [categoryPredictionHistoryProvider]: quando o
/// stream emite (transação criada/editada/excluída), o modelo é remontado. O
/// custo de treino é pago uma vez por mudança, e cada previsão reutiliza o
/// modelo. Acima de [kCategoryTokenModelIsolateThreshold] transações o treino
/// roda em isolate via [compute], fora da thread de UI (§9 da tarefa 83).
final categoryTokenModelProvider =
    FutureProvider.family<CategoryTokenModel, TransactionType>((
      ref,
      type,
    ) async {
      final history = await ref.watch(
        categoryPredictionHistoryProvider(type).future,
      );
      final now = DateTime.now();
      if (history.length > kCategoryTokenModelIsolateThreshold) {
        return compute(
          _trainCategoryTokenModel,
          _CategoryTokenModelTrainingArgs(history: history, now: now),
        );
      }
      return CategoryTokenModel.train(history, now: now);
    });

/// Mensagem enviada ao isolate de treino (só dados simples).
class _CategoryTokenModelTrainingArgs {
  const _CategoryTokenModelTrainingArgs({
    required this.history,
    required this.now,
  });

  final List<TransactionModel> history;
  final DateTime now;
}

/// Treino puro executado em isolate — precisa ser função de topo para [compute].
CategoryTokenModel _trainCategoryTokenModel(
  _CategoryTokenModelTrainingArgs args,
) {
  return CategoryTokenModel.train(args.history, now: args.now);
}
