---
type: Task
id: "86"
title: "Regras de categorização do usuário"
description: "Regras definidas pelo usuário (contém / começa com / igual / regex sobre descrição ou favorecido) que têm precedência sobre a predição estatística ao sugerir categoria no lançamento rápido, no formulário e nas importações, com tela de gestão, teste e aplicação às transações existentes."
tags: [feature, categorização, regras, drift, sync, importação]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 19/20
---

## 1. Objetivo

Dar ao usuário controle determinístico sobre a categoria: "descrição contém
`uber` → Transporte". A regra vence o palpite estatístico da
[task 83](83-inteligencia-on-device-sem-llm.md) e vale em todos os pontos em
que o app sugere categoria.

## 2. Decisões

- **Tabela `categorization_rules` (schema v26)** com FK para `categories`
  (cascade) e `entities` (set null). `priority` menor = avaliada primeiro.
- **Motor puro** em `domain/usecases/apply_categorization_rules.dart`:
  `applyRules`, `ruleMatches`, `validateRulePattern`, `tryCompileRuleRegex`.
  Comparação sem caixa e sem acento (regex: só sem caixa, texto original).
  Regex inválida nunca lança — a regra simplesmente não casa; o texto alvo é
  truncado em 500 caracteres antes de avaliar uma regex.
- **Encaixe no preditor existente**, sem duplicar a cadeia:
  `predictCategoryWithSource` ganhou os parâmetros opcionais `rules` e
  `entityName` e o sinal `PredictionSource.rule`, avaliado antes de
  entidade/descrição/palavras/geral. `predictCategory` mantém a assinatura.
- **Sync.** Tipo de entidade `categorization_rule` (enqueue no DAO, backfill
  e merge last-write-wins em `sync_service.dart`). Regra cuja categoria ainda
  não existe no aparelho é ignorada no merge.
- **Aplicar às existentes** troca só `categoryId`/`updatedAt` (não recria
  entries) e enfileira o sync de cada transação. Ignora transferências e
  transações divididas.

## 3. Subtarefas

### Dados
- [x] Tabela `CategorizationRules` + índice `(isActive, priority)`
- [x] Migration v26 (`createTable` + `createIndex`)
- [x] `CategorizationRulesDao` (watch/get/insert/update/reorder/delete + enqueue de sync)
- [x] `CategorizationRuleRepository` (validação do padrão antes de gravar)
- [x] Sync: payload, backfill, merge e `_isSupportedEntity`

### Domínio
- [x] Modelo `CategorizationRule`, `RuleMatchType`, `RuleTargetField`
- [x] `applyRules` com ordenação por prioridade, filtro por tipo e `allowedCategoryIds`
- [x] Validação (`validateRulePattern`) e regex inválida sem exceção

### Integração
- [x] `predictCategoryWithSource(rules:, entityName:)` + `PredictionSource.rule`
- [x] Lançamento rápido (`quick_transaction_sheet.dart`)
- [x] Formulário completo (`transaction_form_screen.dart`): preenche a categoria de um lançamento novo ainda sem categoria
- [x] Importação PDF/OCR (`PdfImportNotifier.commitImport`): categoria da regra aplicada ao gravar
- [x] Importação OFX/CSV (task 87): regra primeiro, preditor depois, visível na revisão

### UI
- [x] `CategorizationRulesScreen` (`/categorization-rules`): listar, criar, editar, reordenar por arrasto, ativar/desativar, excluir
- [x] "Testar regra" (quantas transações casam) e "Aplicar às existentes" com confirmação
- [x] Acessos: Mais › Automação, ícone na AppBar de Categorias e "Criar regra a partir desta transação" na edição de transação

### Pendências
- [x] Testes: motor (`apply_categorization_rules_test`), repositório, migration v26, merge de sync (`sync_service_test` › regra de categorização no pull), precedência no preditor (`predict_category_test`), revisão de PDF e backup JSON
- [ ] Validação manual em aparelho (Android e Linux) — depende do dono
- [x] Categoria vinda de regra visível na **revisão** de PDF/OCR ("<categoria> · regra"), recalculada ao editar descrição/tipo; a gravação usa a mesma sugestão
- [x] Regras no backup/exportação JSON (`categorization_rules`, opcional na restauração) e no CLI/TUI: tela "Regras de categorização" (criar, editar, ativar, reordenar, testar/aplicar, excluir), `bestfin add` e importação de PDF da TUI aplicam as regras

## 4. Arquivos

- `lib/core/database/tables/categorization_rules.dart`
- `lib/core/database/daos/categorization_rules_dao.dart`
- `lib/core/database/app_database.dart` (schema v26)
- `lib/features/categorization_rules/` (domain, data, presentation)
- `lib/features/transactions/domain/usecases/predict_category.dart`
- `lib/features/sync/data/services/sync_service.dart`

Conceito OKF: [Regras de Categorização](../okf/features/categorization-rules.md).
