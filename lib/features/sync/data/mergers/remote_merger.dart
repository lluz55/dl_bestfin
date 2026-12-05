import 'package:bestfin/core/database/app_database.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

/// Aplica no banco local os registros de um tipo de entidade recebidos no
/// pull do sync (relay → Drift).
///
/// Cada implementação segue o mesmo contrato: last-write-wins por
/// `updated_at`, `is_deleted` vira delete local, e referências (FKs) que ainda
/// não existem neste aparelho degradam para `null` ou fazem o registro ser
/// ignorado — nunca derrubam o pull inteiro. A ordem em que os tipos são
/// aplicados fica em `sync_merge_order.dart`.
abstract class RemoteMerger {
  RemoteMerger(this.db);

  final AppDatabase db;

  /// Valor de `entityType` (tag `t` do evento) que este merger aplica.
  String get entityType;

  /// Aplica um registro já decodificado. [row] sempre traz `id`,
  /// `is_deleted` e `updated_at` (preenchidos pelo `SyncService`).
  Future<void> merge(Map<String, dynamic> row);

  /// Returns [id] when the referenced row exists locally, null otherwise.
  @protected
  Future<String?> fkOrNull(String tableName, String? id) async {
    if (id == null) return null;
    final rows = await db
        .customSelect(
          'SELECT 1 FROM $tableName WHERE id = ? LIMIT 1',
          variables: [Variable<String>(id)],
        )
        .get();
    return rows.isEmpty ? null : id;
  }
}
