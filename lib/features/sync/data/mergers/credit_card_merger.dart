import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// Aplica `credit_card` remoto. A conta é FK obrigatória: sem ela localmente o
/// cartão é ignorado (com log) em vez de violar a constraint.
class CreditCardMerger extends RemoteMerger {
  CreditCardMerger(super.db);

  @override
  String get entityType => 'credit_card';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.creditCards,
    )..where((c) => c.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.creditCards)..where((c) => c.id.equals(id))).go();
      return;
    }

    final resolvedAccountId = await fkOrNull(
      'accounts',
      row['account_id'] as String?,
    );

    if (resolvedAccountId == null) {
      debugPrint('[Sync] Credit card $id ignorado: conta não encontrada');
      return;
    }

    await db
        .into(db.creditCards)
        .insertOnConflictUpdate(
          CreditCardsCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            limitAmount: Value(row['limit_amount'] as int? ?? 0),
            closingDay: Value(row['closing_day'] as int? ?? 5),
            dueDay: Value(row['due_day'] as int? ?? 10),
            accountId: Value(resolvedAccountId),
            color: Value(row['color'] as String?),
            minPaymentPercent: Value(row['min_payment_percent'] as int? ?? 15),
            isArchived: Value(row['is_archived'] as bool? ?? false),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
