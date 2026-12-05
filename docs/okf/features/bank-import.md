---
type: Feature
title: Importação OFX/CSV
description: Importação de extratos bancários e de cartão em OFX e CSV, com mapeamento de colunas, deduplicação e revisão antes de gravar.
tags: [importação, ofx, csv, extrato, deduplicação]
timestamp: 2026-12-05T00:00:00Z
---

## Responsabilidade

Importar o extrato do banco (task 87). Não confundir com a importação
CSV/JSON de [Backup & Export](backup.md), que lê o formato do próprio app, nem
com a [Importação PDF](pdf-import.md) de comprovantes.

## Fluxo

1. `BankImportScreen` (`/bank-import`): escolher arquivo (`file_picker`).
2. O formato é decidido pelo **conteúdo** (`OfxParser.looksLikeOfx`), não
   pela extensão. CSV passa por auto-detecção e `CsvMappingEditor`.
3. Escolher conta ou cartão de destino (`AccountSelector`).
4. `BankImportNotifier.prepareReview`: deduplicação + categoria sugerida.
5. `BankImportReviewScreen` (`/bank-import/review`): revisão.
6. `CommitBankImport` → `CreateTransactionsBulk` (tudo-ou-nada).

## Parsers (domínio, Dart puro, sem dependência nova)

| Arquivo | Papel |
|---|---|
| `domain/parsers/statement_text.dart` | `decodeStatementBytes` (UTF-8 estrito → Windows-1252 via `decodeWindows1252`, limite de 5 MB, rejeita binário), `parseStatementAmount`, `buildStatementDate` |
| `domain/parsers/ofx_parser.dart` | OFX 1.x (SGML) e 2.x (XML): `STMTTRN` com `DTPOSTED`, `TRNAMT`, `FITID`, `NAME`/`MEMO`; `CCSTMTRS` marca cartão; `TRNTYPE` só decide o sinal quando o valor vem sem sinal |
| `domain/parsers/csv_statement_parser.dart` | leitura com aspas, separador `;` `,` tab `|`, `CsvColumnMapping` (data, descrição, valor ou débito/crédito, formato de data, separador decimal, inversão de sinal) |
| `domain/models/bank_statement.dart` | limites e `BankStatementCollector` (validações comuns) |

Linha malformada vira aviso e é ignorada; só problema do arquivo inteiro
lança `BankImportException`. Limites: 5 MB, 5000 lançamentos, datas entre
2000 e hoje + 1 ano, valor não zero até R$ 999.999.999,99, descrição ≤ 255.

## Deduplicação

`transactions.externalId` (schema v26, indexado, sincronizado como
`external_id`):

- `ofx:<destino>:<FITID>` quando o FITID é único no arquivo;
- `hash:<sha256>` de (destino, data, valor com sinal, descrição dobrada)
  para CSV ou FITID repetido; linhas idênticas ganham contador de ocorrência.

`ResolveBankImportDuplicates` marca cada linha:

| Status | Critério | Na revisão |
|---|---|---|
| `alreadyImported` | `externalId` já existe | desmarcada, "Já importado em …" |
| `probable` | mesmo destino, tipo e valor, data ±2 dias | desmarcada, "Provável duplicata…" |
| `none` | — | marcada |

Crédito em extrato de **cartão** (pagamento de fatura, estorno) entra
desmarcado (`needsAttention`).

## Categoria sugerida

Regras do usuário ([Regras de Categorização](categorization-rules.md))
primeiro; depois `predictCategoryWithSource`, aceitando só os sinais
`description` e `tokens` — o fallback "categoria mais frequente" marcaria o
extrato inteiro igual. O usuário pode trocar a categoria por linha.

## Gravação

`BulkTransactionItem` carrega `creditCardId`, `externalId` e `source`
(`ofx`/`csv`). Conta gera entries (partida dobrada do repositório); cartão
grava `rawAmount`, sem entries, como o formulário.

## Entradas e edição

- **Compartilhar para o BestFin (Android):** o `intent-filter` aceita os tipos
  de OFX/CSV e `application/octet-stream`; a `MainActivity` normaliza em
  `application/x-ofx`/`text/csv` (genéricos só pela extensão do nome).
  `SharedIntakeRoute` manda um extrato sozinho para `/bank-import` (o
  temporário é apagado após a leitura); em lote misto, comprovantes têm
  prioridade e os extratos são descartados.
- **Atalho** "Tem o extrato em OFX ou CSV?" na tela Importar PDF.
- **TUI:** "Importar extrato" (`lib/cli/tui/screens/bank_import_screen.dart`)
  — mapeamento CSV automático (com opção de inverter sinal), deduplicação,
  categoria por regra e gravação pelo mesmo `CommitBankImport`.
- **Edição por linha** na revisão (`EditStatementEntrySheet`): descrição, data
  e valor, validados por `validateEditedStatementEntry`. O `externalId` é o
  da linha original, então a reimportação continua reconhecida.

## Dependências

- [Transações](transactions.md), [Contas](accounts.md), [Cartões](credit-cards.md)
- [Regras de Categorização](categorization-rules.md)
- [Sincronização](sync.md)
