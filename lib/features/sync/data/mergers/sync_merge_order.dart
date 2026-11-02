import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/account_merger.dart';
import 'package:bestfin/features/sync/data/mergers/budget_merger.dart';
import 'package:bestfin/features/sync/data/mergers/categorization_rule_merger.dart';
import 'package:bestfin/features/sync/data/mergers/category_merger.dart';
import 'package:bestfin/features/sync/data/mergers/credit_card_merger.dart';
import 'package:bestfin/features/sync/data/mergers/entity_merger.dart';
import 'package:bestfin/features/sync/data/mergers/financing_merger.dart';
import 'package:bestfin/features/sync/data/mergers/goal_merger.dart';
import 'package:bestfin/features/sync/data/mergers/installment_plan_merger.dart';
import 'package:bestfin/features/sync/data/mergers/investment_merger.dart';
import 'package:bestfin/features/sync/data/mergers/invoice_merger.dart';
import 'package:bestfin/features/sync/data/mergers/priority_merger.dart';
import 'package:bestfin/features/sync/data/mergers/recurring_rule_merger.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:bestfin/features/sync/data/mergers/transaction_merger.dart';

/// Ordem de aplicação dos registros de um pull, por tipo de entidade — a
/// única fonte dessa ordem. Índice menor = aplicado antes; dentro do mesmo
/// nível, por `updatedAt` do evento.
///
/// O motivo é integridade referencial: `foreign_keys` está ON e os mergers
/// ignoram (ou degradam para `null`) referências a linhas que ainda não
/// existem localmente. Num primeiro pareamento tudo chega no mesmo pull, então
/// quem é referenciado precisa ser aplicado antes de quem referencia:
///
/// 0. `category`, `account`, `entity` — não referenciam outras entidades
///    sincronizadas.
/// 1. `goal` (→ conta, categorias), `credit_card` (→ conta, FK obrigatória),
///    `budget` (→ categorias), `priority` (→ conta, categorias).
/// 2. `invoice` (→ cartão, FK obrigatória).
/// 3. `transaction` (→ categoria, contas dos entries, favorecido, meta,
///    cartão, fatura), além de `financing` e `investment` (sem FKs) e
///    `categorization_rule` (→ categoria obrigatória, favorecido opcional).
/// 4. `recurring_rule` e `installment_plan` — as FKs vão **delas para**
///    `transactions` (`base_transaction_id`/`origin_transaction_id`) e o merge
///    descarta a regra/plano se a transação ainda não existe. Em
///    `transactions`, `recurringRuleId`/`installmentPlanId` são texto simples
///    (sem FK), então aplicar a transação antes é seguro.
const List<List<String>> kSyncMergeOrder = [
  ['category', 'account', 'entity'],
  ['goal', 'credit_card', 'budget', 'priority'],
  ['invoice'],
  ['transaction', 'financing', 'investment', 'categorization_rule'],
  ['recurring_rule', 'installment_plan'],
];

final Map<String, int> _priorityByType = {
  for (var i = 0; i < kSyncMergeOrder.length; i++)
    for (final type in kSyncMergeOrder[i]) type: i,
};

/// Prioridade de [entityType] em [kSyncMergeOrder]. Tipos desconhecidos (que
/// o pull descarta) ficam no nível de `transaction`, como antes da extração.
int syncMergePriority(String entityType) =>
    _priorityByType[entityType] ?? _priorityByType['transaction']!;

/// Um merger por tipo de [kSyncMergeOrder], indexado por `entityType`.
Map<String, RemoteMerger> buildRemoteMergers(AppDatabase db) {
  final mergers = <RemoteMerger>[
    CategoryMerger(db),
    AccountMerger(db),
    EntityMerger(db),
    GoalMerger(db),
    CreditCardMerger(db),
    BudgetMerger(db),
    PriorityMerger(db),
    InvoiceMerger(db),
    TransactionMerger(db),
    FinancingMerger(db),
    InvestmentMerger(db),
    CategorizationRuleMerger(db),
    RecurringRuleMerger(db),
    InstallmentPlanMerger(db),
  ];
  assert(
    mergers.length == _priorityByType.length &&
        mergers.every((m) => _priorityByType.containsKey(m.entityType)),
    'Todo merger precisa estar em kSyncMergeOrder (e vice-versa).',
  );
  return {for (final m in mergers) m.entityType: m};
}
