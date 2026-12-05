import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/features/sync/data/mergers/remote_merger.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

/// Aplica `financing` remoto (com as parcelas embutidas).
class FinancingMerger extends RemoteMerger {
  FinancingMerger(super.db);

  @override
  String get entityType => 'financing';

  @override
  Future<void> merge(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null) return;

    final local = await (db.select(
      db.financings,
    )..where((f) => f.id.equals(id))).getSingleOrNull();

    final remoteUpdatedAt = DateTime.tryParse(
      row['updated_at'] as String? ?? '',
    );
    if (local != null && remoteUpdatedAt != null) {
      if (local.updatedAt.isAfter(remoteUpdatedAt)) return;
    }

    final isDeleted = row['is_deleted'] as bool? ?? false;
    if (isDeleted) {
      await (db.delete(
        db.financingInstallments,
      )..where((i) => i.financingId.equals(id))).go();
      await (db.delete(db.financings)..where((f) => f.id.equals(id))).go();
      return;
    }

    await db
        .into(db.financings)
        .insertOnConflictUpdate(
          FinancingsCompanion(
            id: Value(id),
            name: Value(row['name'] as String? ?? ''),
            totalAmount: Value(row['total_amount'] as int? ?? 0),
            outstandingBalance: Value(row['outstanding_balance'] as int? ?? 0),
            interestRate: Value(
              (row['interest_rate'] as num?)?.toDouble() ?? 0,
            ),
            totalInstallments: Value(row['total_installments'] as int? ?? 1),
            amortizationSystem: Value(
              row['amortization_system'] as String? ?? 'price',
            ),
            updatedAt: Value(remoteUpdatedAt ?? DateTime.now()),
            createdAt: Value(
              DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.now(),
            ),
          ),
        );

    final rawInstallments = row['installments'];
    if (rawInstallments is List) {
      await (db.delete(
        db.financingInstallments,
      )..where((i) => i.financingId.equals(id))).go();
      for (final rawInst in rawInstallments.whereType<Map>()) {
        final inst = Map<String, dynamic>.from(rawInst);
        final dueDate = DateTime.tryParse(inst['due_date'] as String? ?? '');
        if (dueDate == null) continue;
        await db
            .into(db.financingInstallments)
            .insertOnConflictUpdate(
              FinancingInstallmentsCompanion.insert(
                id: inst['id'] as String? ?? const Uuid().v4(),
                financingId: id,
                number: inst['number'] as int? ?? 1,
                amortizationValue: inst['amortization_value'] as int? ?? 0,
                interestValue: inst['interest_value'] as int? ?? 0,
                totalValue: inst['total_value'] as int? ?? 0,
                remainingBalance: inst['remaining_balance'] as int? ?? 0,
                dueDate: dueDate,
                paidDate: Value(
                  DateTime.tryParse(inst['paid_date'] as String? ?? ''),
                ),
                createdAt: Value(
                  DateTime.tryParse(inst['created_at'] as String? ?? '') ??
                      DateTime.now(),
                ),
              ),
            );
      }
    }
  }
}
