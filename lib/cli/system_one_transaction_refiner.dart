import 'package:bestfin/cli/parse_result.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/intelligence/domain/system_one.dart';

/// Decisões limitadas para refinar tipo e categoria do parser heurístico.
///
/// Valor, descrição e contas continuam sob lógica determinística. Em erro,
/// baixa confiança ou resposta inválida, preserva integralmente o resultado
/// original.
class SystemOneTransactionRefiner {
  const SystemOneTransactionRefiner({
    required this.client,
    required this.model,
    this.minimumConfidence = 0.65,
  });

  static const typeQuestionId = 'transaction_type';
  static const categoryQuestionId = 'category';

  final SystemOneClient client;
  final String model;
  final double minimumConfidence;

  Future<ParsedTransaction?> refine(
    ParsedTransaction base,
    String phrase, {
    required List<Category> categories,
  }) async {
    final compatibleCategories = categories
        .where((category) => category.type == base.type.name)
        .take(255)
        .toList();
    final questions = <String, SystemOneQuestion>{
      typeQuestionId: const ChoiceQuestion(
        instructions: 'Classifique o tipo da transação descrita em `phrase`.',
        criteria: {
          'expense': 'Dinheiro sai para pagar uma compra, conta ou serviço.',
          'income': 'Dinheiro entra como salário, venda, reembolso ou receita.',
          'transfer': 'Dinheiro move entre duas contas da mesma pessoa.',
        },
      ),
      if (base.type != TransactionType.transfer &&
          compatibleCategories.isNotEmpty)
        categoryQuestionId: ChoiceQuestion(
          instructions:
              'Escolha a categoria que melhor descreve `phrase`. Use somente os IDs fornecidos.',
          criteria: {
            for (final category in compatibleCategories)
              category.id: category.name,
          },
        ),
    };

    try {
      final response = await client.evaluate(
        SystemOneRequest(
          state: {'phrase': phrase},
          model: model,
          questions: questions,
        ),
      );
      return _merge(base, response, compatibleCategories);
    } catch (_) {
      return null;
    }
  }

  ParsedTransaction _merge(
    ParsedTransaction base,
    SystemOneResponse response,
    List<Category> compatibleCategories,
  ) {
    var type = base.type;
    var categoryId = base.categoryId;
    final confidences = Map<String, FieldConfidence>.of(base.confidences);

    final typeAnswer = response.answers[typeQuestionId];
    if (typeAnswer is ChoiceAnswer &&
        typeAnswer.confidence >= minimumConfidence) {
      final parsedType = TransactionType.values
          .where((candidate) => candidate.name == typeAnswer.choice)
          .firstOrNull;
      if (parsedType != null) {
        type = parsedType;
        confidences['type'] = FieldConfidence.high;
        if (type == TransactionType.transfer) {
          categoryId = null;
          confidences['category'] = FieldConfidence.high;
        }
      }
    }

    final categoryAnswer = response.answers[categoryQuestionId];
    final allowedIds = compatibleCategories
        .map((category) => category.id)
        .toSet();
    if (type == base.type &&
        type != TransactionType.transfer &&
        categoryAnswer is ChoiceAnswer &&
        categoryAnswer.confidence >= minimumConfidence &&
        allowedIds.contains(categoryAnswer.choice)) {
      categoryId = categoryAnswer.choice;
      confidences['category'] = FieldConfidence.high;
    }

    return ParsedTransaction(
      type: type,
      amountCents: base.amountCents,
      accountId: base.accountId,
      toAccountId: base.toAccountId,
      categoryId: categoryId,
      description: base.description,
      confidences: confidences,
      rawPhrase: base.rawPhrase,
    );
  }
}
