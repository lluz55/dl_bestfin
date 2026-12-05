---
type: Architecture Pattern
title: Padrões Drift (SQLite)
description: Como tabelas, DAOs e migrations são estruturados no BestFin.
tags: [drift, sqlite, database, orm]
timestamp: 2026-06-29T00:00:00Z
---

## Estrutura

```
lib/core/database/
├── app_database.dart       # Classe AppDatabase — registra todas as tabelas e DAOs
├── app_database.g.dart     # GERADO — nunca editar manualmente
├── tables/                 # Definições de tabelas (uma por arquivo)
│   ├── transactions.dart
│   ├── entries.dart
│   ├── accounts.dart
│   └── ...
└── daos/                   # DAOs globais (um por domínio)
    ├── transactions_dao.dart
    ├── accounts_dao.dart
    └── ...
```

DAOs específicos de feature ficam em `features/<name>/data/`.

## Regras

- **NUNCA edite `*.g.dart`** — são gerados pelo build_runner.
- Use a API tipada do Drift; **jamais SQL com concatenação manual** de input do usuário (risco de SQL injection).
- Toda mudança de schema (nova coluna, nova tabela) requer um `MigrationStep` em `app_database.dart`.
- Valores monetários são sempre `INTEGER` em **centavos** — nunca `REAL`/`DOUBLE`.

## Exemplo de Tabela

```dart
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().withLength(max: 36)();
  DateTimeColumn get date => dateTime()();
  TextColumn get description => text()();
  IntColumn get amountInCents => integer()();
  TextColumn get type => text()();           // expense | income | transfer
  TextColumn get categoryId => text().nullable()();
  BoolColumn get isRecurring => boolean().withDefault(const Constant(false))();
}
```

## Exemplo de DAO

```dart
@DriftAccessor(tables: [Transactions, Entries])
class TransactionsDao extends DatabaseAccessor<AppDatabase>
    with _$TransactionsDaoMixin {
  TransactionsDao(super.db);

  Stream<List<Transaction>> watchAll() => select(transactions).watch();

  Future<int> insertTransaction(TransactionsCompanion tx) =>
      into(transactions).insert(tx);
}
```

## Migrations

```dart
// Em app_database.dart
@override
MigrationStrategy get migration => MigrationStrategy(
  from: (m, details) async {
    if (details.hadDatabase) {
      await m.addColumn(transactions, transactions.sentiment);
    }
  },
);
```

## Schema atual

`schemaVersion` = **27**. A v27 acrescentou `installment_plans.updatedAt`
(tabela recriada via `TableMigration`, porque o SQLite não aceita `ADD COLUMN`
com default não-constante; planos antigos herdam o `createdAt`) — base do
last-write-wins do sync de parcelamentos. A v26 criou `categorization_rules`
(+ índice) e a coluna `transactions.externalId` (+ índice) — ver
[Regras de Categorização](../features/categorization-rules.md) e
[Importação OFX/CSV](../features/bank-import.md). Cada versão é um bloco
`if (from < N)` em `onUpgrade`, em `app_database.dart`.

### Teste de migração (obrigatório a cada bump)

Cada bump de `schemaVersion` ganha:

1. uma entrada em `kSchemaDowngrades` (`test/database/migration_test_helper.dart`)
   com o SQL que desfaz, no schema atual, o que a versão acrescentou;
2. um `test/database/migration_vNN_test.dart` usando `MigrationTestDb`:
   `createAtVersion(NN - 1, seed: …)` simula o banco antigo, `open()` roda as
   migrações e `userVersion`/`columnNames`/`indexNames` verificam o resultado.

Sem a entrada do passo 1, `createAtVersion` falha para qualquer versão
anterior — inclusive nos testes de migrações mais velhas.

Geração de código: `nix develop -c flutter pub run build_runner build`
(`dart run build_runner` falha na resolução de dependências do Flutter SDK).

## Valores Monetários

Sempre `amountInCents: INTEGER`. Para exibir: `CurrencyFormatter.format(amountInCents)` em `lib/core/utils/currency_formatter.dart`.
