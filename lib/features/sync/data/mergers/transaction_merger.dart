import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// Aplica `transaction` remota (com entries e splits embutidos).
class TransactionMerger extends RemoteMerger {
  TransactionMerger(super.db);

  @override
  String get entityType => 'transaction';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.transactions)..where((t) => t.id.equals(id))).go();
      return;
    }

    // foreign_keys is ON and these referenced entities either aren't synced at
    // all (goals, credit cards, invoices, entities) or may not have arrived
    // yet — a dangling reference must degrade to null instead of failing the
    // insert and dropping the whole transaction on this device.
    final categoryId = await fkOrNull(
      'categories',
      row['category_id'] as String?,
    );
    final entityId = await fkOrNull('entities', row['entity_id'] as String?);
    final goalId = await fkOrNull('goals', row['goal_id'] as String?);
    final creditCardId = await fkOrNull(
      'credit_cards',
      row['credit_card_id'] as String?,
    );
    final invoiceId = await fkOrNull('invoices', row['invoice_id'] as String?);

    await db
        .into(db.transactions)
        .insertOnConflictUpdate(
          TransactionsCompanion(
            id: Value(id),
            date: Value(
              DateTime.tryParse(row['date'] as String? ?? '') ?? DateTime.now(),
            ),
            description: Value(row['description'] as String? ?? ''),
            type: Value(row['type'] as String? ?? 'expense'),
            sentiment: Value(row['sentiment'] as String?),
            notes: Value(row['notes'] as String?),
            categoryId: Value(categoryId),
            entityId: Value(entityId),
            goalId: Value(goalId),
            installmentPlanId: Value(row['installment_plan_id'] as String?),
            installmentNumber: Value(row['installment_number'] as int?),
            recurringRuleId: Value(row['recurring_rule_id'] as String?),
            groupId: Value(row['group_id'] as String?),
            // Ausente em payloads de versões antigas: mantém o valor local.
            externalId: row.containsKey('external_id')
                ? Value(row['external_id'] as String?)
                : const Value.absent(),
            creditCardId: Value(creditCardId),
            rawAmount: Value(row['raw_amount'] as int?),
            invoiceId: Value(invoiceId),
            isCompleted: Value(row['is_completed'] as bool? ?? true),
            isConfirmed: Value(row['is_confirmed'] as bool? ?? true),
            source: Value(row['source'] as String?),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );

    final rawEntries = row['entries'];
    if (rawEntries is List) {
      await (db.delete(
        db.entries,
      )..where((e) => e.transactionId.equals(id))).go();
      for (final rawEntry in rawEntries.whereType<Map>()) {
        final entry = Map<String, dynamic>.from(rawEntry);
        final accountId = entry['account_id'] as String?;
        final amount = entry['amount'] as int?;
        final type = entry['type'] as String?;
        if (accountId == null || amount == null || type == null) continue;
        if (await fkOrNull('accounts', accountId) == null) {
          debugPrint(
            '[Sync] Entry ignorada: conta $accountId ainda não existe '
            'localmente (transação $id)',
          );
          continue;
        }
        await db
            .into(db.entries)
            .insertOnConflictUpdate(
              EntriesCompanion.insert(
                id: entry['id'] as String? ?? const Uuid().v4(),
                transactionId: id,
                accountId: accountId,
                amount: amount,
                type: type,
                createdAt: Value(
                  DateTime.tryParse(entry['created_at'] as String? ?? '') ??
                      DateTime.now(),
                ),
              ),
            );
      }
    }

    final rawSplits = row['splits'];
    if (rawSplits is List) {
      await (db.delete(
        db.transactionSplits,
      )..where((s) => s.transactionId.equals(id))).go();
      for (final rawSplit in rawSplits.whereType<Map>()) {
        final split = Map<String, dynamic>.from(rawSplit);
        final categoryId = split['category_id'] as String?;
        final amount = split['amount'] as int?;
        final description = split['description'] as String?;
        if (amount == null) continue;

        final resolvedCategoryId = await fkOrNull('categories', categoryId);

        await db
            .into(db.transactionSplits)
            .insertOnConflictUpdate(
              TransactionSplitsCompanion.insert(
                id: split['id'] as String? ?? const Uuid().v4(),
                transactionId: id,
                categoryId: Value(resolvedCategoryId),
                amount: amount,
                description: Value(description),
              ),
            );
      }
    }
  }
}
