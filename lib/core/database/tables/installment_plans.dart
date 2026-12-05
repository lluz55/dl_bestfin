import 'package:drift/drift.dart';
import 'transactions.dart';

@TableIndex(
  name: 'installment_plans_origin_transaction_idx',
  columns: {#originTransactionId},
)
@DataClassName('InstallmentPlan')
class InstallmentPlans extends Table {
  TextColumn get id => text()();
  TextColumn get originTransactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get totalInstallments => integer()();
  IntColumn get installmentValue => integer()(); // in cents
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  // Última edição do plano (schema v27) — base do last-write-wins do sync.
  // Planos anteriores à v27 herdam o createdAt na migração.
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
