import 'package:drift/drift.dart';
import '../app_database.dart';
import '../tables/transactions.dart';
import '../tables/entries.dart';
import 'package:uuid/uuid.dart';

part 'transactions_dao.g.dart';

@DriftAccessor(tables: [Transactions, Entries])
class TransactionsDao extends DatabaseAccessor<AppDatabase>
    with _$TransactionsDaoMixin {
  TransactionsDao(AppDatabase db) : super(db);

  Stream<List<Transaction>> watchAllTransactions() {
    return (select(transactions)
          ..where((t) => t.isConfirmed.equals(true))
          ..orderBy([
            (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
          ]))
        .watch();
  }

  Stream<List<Transaction>> watchSuggestedTransactions() {
    return (select(transactions)
          ..where((t) => t.isConfirmed.equals(false))
          ..orderBy([
            (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
          ]))
        .watch();
  }

  Future<void> confirmTransaction(String id) async {
    await (update(transactions)..where((t) => t.id.equals(id))).write(
      const TransactionsCompanion(isConfirmed: Value(true)),
    );
  }

  Future<Transaction> getTransactionById(String id) {
    return (select(transactions)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<Transaction?> findTransactionById(String id) {
    return (select(
      transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Ids de transações pendentes (isCompleted = false) com data de hoje ou
  /// futura — candidatas a receber um lembrete de notificação. Inclui as de
  /// hoje (não só as estritamente futuras) para que a antecedência "no dia"
  /// ainda dispare no próprio dia.
  Future<List<String>> getReminderCandidateTransactionIds() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final query = select(transactions)
      ..where(
        (t) =>
            t.isCompleted.equals(false) &
            t.date.isBiggerOrEqualValue(todayStart),
      );
    return query.map((t) => t.id).get();
  }

  /// Partida dobrada (Double-entry accounting):
  /// Para despesa: credit da conta e debit da despesa (categoria).
  /// Porém o entries só mapeia Accounts. Então por enquanto
  /// armazenaremos apenas os entries das Accounts, pois nossa Tabela Entries
  /// requer `accountId` (que aponta para Accounts).
  ///
  /// Como o Entry exige `accountId` apontando pra uma Account real,
  /// a contabilidade dupla estrita precisaria que as categorias de Despesa/Receita
  /// também fossem "Contas Contábeis", ou permitisse `accountId` nulo para a contrapartida.
  ///
  /// Vamos rever essa abordagem: O modelo pede 2 entries com 'accountId'.
  /// Se é um pagamento, sai da Conta Corrente. O entry será 'credit' na Conta Corrente.
  /// A contrapartida seria a Categoria, mas Entry exige accountId.
  /// Como Entry restringe a Account, usaremos uma solução de Single-Entry pra conta
  /// mas com 2 registros apenas em transferências?
  /// A documentação pede exatamente 2 entries com account_id.
  /// A contrapartida requer a remoção do restrict para accountId ou a conta de contrapartida será ignorada.
  /// Vou gerar o insert transaction simples para que possamos adaptar.

  Future<void> createTransaction({
    required TransactionsCompanion data,
    required String accountId,
    required int amount,
    String? toAccountId, // For transfers
  }) async {
    await transaction(() async {
      final transactionId = const Uuid().v4();
      final type = data.type.value; // income, expense, transfer

      await into(transactions).insert(data.copyWith(id: Value(transactionId)));

      if (type == 'expense') {
        // Credit the source account
        await into(entries).insert(
          EntriesCompanion.insert(
            id: const Uuid().v4(),
            transactionId: transactionId,
            accountId: accountId,
            amount: amount,
            type: 'credit', // credit decreases assets
          ),
        );
        // Note: Full double entry would add a debit to an expense account,
        // but we only track asset accounts in the Accounts table currently.
      } else if (type == 'income') {
        // Debit the destination account
        await into(entries).insert(
          EntriesCompanion.insert(
            id: const Uuid().v4(),
            transactionId: transactionId,
            accountId: accountId,
            amount: amount,
            type: 'debit', // debit increases assets
          ),
        );
      } else if (type == 'transfer' && toAccountId != null) {
        // Credit source
        await into(entries).insert(
          EntriesCompanion.insert(
            id: const Uuid().v4(),
            transactionId: transactionId,
            accountId: accountId,
            amount: amount,
            type: 'credit',
          ),
        );
        // Debit destination
        await into(entries).insert(
          EntriesCompanion.insert(
            id: const Uuid().v4(),
            transactionId: transactionId,
            accountId: toAccountId,
            amount: amount,
            type: 'debit',
          ),
        );
      }
    });
  }

  Future<int> deleteTransaction(String id) {
    return (delete(transactions)..where((t) => t.id.equals(id))).go();
  }

  /// Procura a transação cujo `notes` contém a linha
  /// `Comprovante: <receiptId>` — gravada pela importação de comprovantes.
  ///
  /// Usa `contains` do Drift (LIKE com o valor como parâmetro), sem montar
  /// SQL por concatenação. Retorna a mais recente quando houver mais de uma.
  Future<Transaction?> findTransactionByReceiptId(String receiptId) {
    final note = 'Comprovante: ${receiptId.trim()}';
    return (select(transactions)
          ..where((t) => t.notes.contains(note))
          ..orderBy([
            (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Procura a transação com o mesmo [amountCents], [type] e dia de [date].
  ///
  /// O valor de uma transação fica em `entries` (contas) ou em `rawAmount`
  /// (cartão de crédito, que não gera entries), por isso o join aceita os
  /// dois. Usado só para avisar sobre possível duplicata de um comprovante
  /// sem identificador — não desmarca nada.
  Future<Transaction?> findTransactionByAmountTypeAndDate({
    required int amountCents,
    required String type,
    required DateTime date,
  }) {
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    final query = select(transactions).join([
      leftOuterJoin(entries, entries.transactionId.equalsExp(transactions.id)),
    ])..where(transactions.type.equals(type));
    query.where(
      transactions.date.isBiggerOrEqualValue(start) &
          transactions.date.isSmallerThanValue(end),
    );
    query.where(
      entries.amount.equals(amountCents) |
          transactions.rawAmount.equals(amountCents),
    );
    query.orderBy([
      OrderingTerm(expression: transactions.date, mode: OrderingMode.desc),
    ]);
    query.limit(1);
    return query.map((row) => row.readTable(transactions)).getSingleOrNull();
  }

  /// Transações cujo `externalId` está em [externalIds] — reimportação exata
  /// de um extrato OFX/CSV (task 87).
  Future<List<Transaction>> findByExternalIds(List<String> externalIds) async {
    if (externalIds.isEmpty) return const [];
    final found = <Transaction>[];
    // Lotes pequenos para ficar longe do limite de variáveis do SQLite.
    for (var i = 0; i < externalIds.length; i += 400) {
      final end = i + 400 > externalIds.length ? externalIds.length : i + 400;
      final chunk = externalIds.sublist(i, end);
      found.addAll(
        await (select(
          transactions,
        )..where((t) => t.externalId.isIn(chunk))).get(),
      );
    }
    return found;
  }

  /// Transações do destino ([accountId] **ou** [creditCardId]) entre [start]
  /// (inclusive) e [end] (exclusive), com o valor em centavos de cada uma.
  ///
  /// Base da detecção de "provável duplicata" da importação de extratos: o
  /// chamador compara valor e janela de dias em memória. Para conta, o valor
  /// vem do entry daquela conta; para cartão, de `rawAmount`.
  Future<List<({Transaction transaction, int amountCents})>>
  findTransactionsForDestination({
    String? accountId,
    String? creditCardId,
    required DateTime start,
    required DateTime end,
  }) async {
    final inRange =
        transactions.date.isBiggerOrEqualValue(start) &
        transactions.date.isSmallerThanValue(end);

    if (creditCardId != null) {
      final rows =
          await (select(transactions)..where(
                (t) =>
                    t.creditCardId.equals(creditCardId) &
                    t.date.isBiggerOrEqualValue(start) &
                    t.date.isSmallerThanValue(end),
              ))
              .get();
      return [
        for (final tx in rows)
          (transaction: tx, amountCents: tx.rawAmount ?? 0),
      ];
    }
    if (accountId == null) return const [];

    final query = select(transactions).join([
      innerJoin(entries, entries.transactionId.equalsExp(transactions.id)),
    ])..where(inRange & entries.accountId.equals(accountId));
    final rows = await query.get();
    return [
      for (final row in rows)
        (
          transaction: row.readTable(transactions),
          amountCents: row.readTable(entries).amount,
        ),
    ];
  }

  /// Troca a categoria de várias transações de uma vez (aplicação de uma
  /// regra de categorização às transações existentes). Não toca em entries.
  Future<void> setCategoryForTransactions(
    List<String> ids,
    String categoryId,
  ) async {
    if (ids.isEmpty) return;
    final now = DateTime.now();
    for (var i = 0; i < ids.length; i += 400) {
      final end = i + 400 > ids.length ? ids.length : i + 400;
      await (update(
        transactions,
      )..where((t) => t.id.isIn(ids.sublist(i, end)))).write(
        TransactionsCompanion(
          categoryId: Value(categoryId),
          updatedAt: Value(now),
        ),
      );
    }
  }
}
