---
type: Task
id: "87"
title: "Importação de extrato OFX e CSV bancário com deduplicação"
description: "Importar extratos de conta e de cartão em OFX (SGML 1.x e XML 2.x) e CSV bancário com mapeamento de colunas, validação rigorosa, deduplicação por FITID/hash e por semelhança, revisão obrigatória e gravação tudo-ou-nada."
tags: [feature, importação, ofx, csv, deduplicação, extrato]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 19/20
---

## 1. Objetivo

Trazer o extrato do banco para o app sem digitar e sem duplicar: o usuário
escolhe o arquivo e o destino, revisa e confirma.

## 2. Decisões

- **Feature própria `lib/features/bank_import/`**, separada da importação
  CSV/JSON de `features/backup/` (formato do próprio app) e do pipeline de
  PDF/OCR. O modelo `PdfParsedTransaction` é centrado em comprovante
  (instituição, origem OCR, campos de baixa confiança) e não tem categoria
  nem identificador externo, então a revisão usa um modelo próprio
  (`BankImportRow`) e segue o mesmo padrão visual da `PdfReviewScreen`.
- **Parsers escritos à mão, em Dart puro, no domínio** — nenhuma dependência
  nova (`crypto`, já presente, calcula o hash).
- **`transactions.externalId` (schema v26)**, com índice. Guarda
  `ofx:<destino>:<FITID>` ou `hash:<sha256>` de (destino, data, valor com
  sinal, descrição normalizada). FITID repetido dentro do mesmo arquivo é
  tratado como não confiável (cai para hash); linhas idênticas no arquivo
  recebem contador de ocorrência. Propagado no sync como `external_id`
  (payload do repositório, backfill e merge), como foi feito com `groupId`.
- **Duplicatas vêm desmarcadas**: "Já importado" (mesmo `externalId`) e
  "Provável duplicata" (mesmo destino, tipo e valor, data ±2 dias; cada
  transação existente explica no máximo uma linha).
- **Gravação** por `CreateTransactionsBulk` (tudo-ou-nada).
  `BulkTransactionItem` ganhou `creditCardId`, `notes`, `externalId` e
  `source` (opcionais); as transações importadas ficam com `source` = `ofx`
  ou `csv`.
- **Cartão de crédito**: destino cartão grava sem entries (`rawAmount`), como
  o formulário. Créditos no extrato de cartão (pagamento de fatura, estorno)
  entram desmarcados e sinalizados.

## 3. Validação

- Arquivo: máximo de 5 MB, não vazio, sem byte nulo (binário).
- Encoding: UTF-8 estrito (com ou sem BOM), senão Latin-1.
- Limite de 5000 lançamentos por arquivo.
- Por lançamento: data válida entre 01/01/2000 e hoje + 1 ano; valor não
  zero e até R$ 999.999.999,99; descrição sem caracteres de controle e
  truncada em 255.
- Linha malformada é **ignorada e reportada** (contagem exata + até 50
  avisos), sem abortar a leitura.
- Nada é gravado antes da revisão.

## 4. Subtarefas

### Dados
- [x] Coluna `transactions.externalId` + índice + migration v26
- [x] `external_id` no payload de sync, no backfill e no merge
- [x] DAO: `findByExternalIds` e `findTransactionsForDestination`

### Domínio
- [x] `OfxParser` (SGML/XML, `STMTTRN`, `CCSTMTRS`, entidades, CDATA, `TRNTYPE` como fallback de sinal)
- [x] `CsvStatementParser`: leitura com aspas, detecção de separador (`;` `,` tab `|`), cabeçalho, colunas, formato de data e separador decimal
- [x] Mapeamento ajustável: valor único ou débito/crédito separados, inversão de sinal
- [x] `parseStatementAmount`, `decodeStatementBytes`, `BankStatementCollector` (validações comuns)
- [x] `buildImportExternalIds` (FITID / hash com contador de ocorrência)
- [x] `ResolveBankImportDuplicates` (já importado / provável duplicata)
- [x] `CommitBankImport` sobre `CreateTransactionsBulk`

### Apresentação
- [x] `BankImportScreen` (`/bank-import`): arquivo → resumo e avisos → mapeamento CSV → destino (conta ou cartão)
- [x] `CsvMappingEditor`
- [x] `BankImportReviewScreen` (`/bank-import/review`): seleção, categoria por linha, avisos de duplicata
- [x] Categoria sugerida: regras do usuário (task 86) e depois o preditor existente (só sinais de descrição/palavras)
- [x] Ponto de entrada em Mais › Automação e na busca global

### Pendências
- [x] Testes de ponta a ponta (`commit_bank_import_test`): OFX SGML em CP-1252 e CSV no layout de bancos brasileiros (dados fictícios), gravação, partida dobrada, reimportação marcada como "já importado", linha editada e destino cartão
- [ ] Testes com **arquivos reais** exportados pelos bancos do dono (anonimizados) e validação manual em Android e Linux — depende do dono
- [x] Intake de "Compartilhar para o BestFin" para `.ofx`/`.csv`: `intent-filter` com os tipos de OFX/CSV e `application/octet-stream`; a `MainActivity` normaliza em `application/x-ofx`/`text/csv` (genéricos só pela extensão do nome); `SharedIntakeRoute` manda um extrato sozinho para `/bank-import` (lotes mistos: comprovantes primeiro, extratos descartados)
- [x] Atalho "Tem o extrato em OFX ou CSV?" na tela "Importar PDF" e tela "Importar extrato" na TUI (mapeamento CSV automático, regras, deduplicação, gravação tudo-ou-nada)
- [x] Edição de descrição/data/valor por linha na revisão (`EditStatementEntrySheet`, mesmo `externalId`); fallback de encoding em Windows-1252 completo (`decodeWindows1252`)

## 5. Arquivos

- `lib/features/bank_import/` (domain/models, domain/parsers, domain/usecases, data/repositories, presentation)
- `lib/core/database/tables/transactions.dart`, `lib/core/database/daos/transactions_dao.dart`
- `lib/features/transactions/domain/models/bulk_transaction_item.dart`
- `lib/features/transactions/data/repositories/transaction_repository.dart`
- `lib/features/sync/data/services/sync_service.dart`

Conceito OKF: [Importação OFX/CSV](../okf/features/bank-import.md).
