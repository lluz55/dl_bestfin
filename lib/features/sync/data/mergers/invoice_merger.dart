import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// Aplica `invoice` remota. Ignorada quando o cartão ainda não existe localmente.
class InvoiceMerger extends RemoteMerger {
  InvoiceMerger(super.db);

  @override
  String get entityType => 'invoice';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.invoices,
    )..where((i) => i.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(db.invoices)..where((i) => i.id.equals(id))).go();
      return;
    }

    final resolvedCardId = await fkOrNull(
      'credit_cards',
      row['credit_card_id'] as String?,
    );
    if (resolvedCardId == null) {
      debugPrint(
        '[Sync] Invoice $id ignorado: cartão de crédito não encontrado',
      );
      return;
    }

    await db
        .into(db.invoices)
        .insertOnConflictUpdate(
          InvoicesCompanion(
            id: Value(id),
            creditCardId: Value(resolvedCardId),
            month: Value(row['month'] as int? ?? 1),
            year: Value(row['year'] as int? ?? 2026),
            status: Value(row['status'] as String? ?? 'open'),
            closingDate: Value(
              DateTime.tryParse(row['closing_date'] as String? ?? '') ??
                  DateTime.now(),
            ),
            dueDate: Value(
              DateTime.tryParse(row['due_date'] as String? ?? '') ??
                  DateTime.now(),
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
