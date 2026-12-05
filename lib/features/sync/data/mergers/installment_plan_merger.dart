import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// Aplica `installment_plan` remoto. Ignorado quando a transação de origem não
/// existe localmente — por isso roda depois de `transaction` (ver `kSyncMergeOrder`).
class InstallmentPlanMerger extends RemoteMerger {
  InstallmentPlanMerger(super.db);

  @override
  String get entityType => 'installment_plan';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.installmentPlans,
    )..where((p) => p.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    // Last-write-wins por updatedAt (schema v27; antes comparava com
    // createdAt e qualquer edição remota sobrescrevia a local). Payloads de
    // versões antigas mandam `updated_at` = `created_at`: valem como "editado
    // na criação" — vencem um plano local nunca editado e perdem para uma
    // edição local posterior. Sem `updated_at` (tombstones), o SyncService
    // preenche com o horário do evento.
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(
        db.installmentPlans,
      )..where((p) => p.id.equals(id))).go();
      return;
    }

    final resolvedOriginTxId = await fkOrNull(
      'transactions',
      row['origin_transaction_id'] as String?,
    );
    if (resolvedOriginTxId == null) {
      debugPrint(
        '[Sync] Installment plan $id ignorado: transação de origem não encontrada',
      );
      return;
    }

    await db
        .into(db.installmentPlans)
        .insertOnConflictUpdate(
          InstallmentPlansCompanion(
            id: Value(id),
            originTransactionId: Value(resolvedOriginTxId),
            totalInstallments: Value(row['total_installments'] as int? ?? 1),
            installmentValue: Value(row['installment_value'] as int? ?? 0),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );
  }
}
