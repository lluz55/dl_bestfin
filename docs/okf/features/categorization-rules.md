---
type: Feature
title: Regras de Categorização
description: Regras do usuário (texto ou regex sobre descrição/favorecido) com precedência sobre a predição estatística de categoria.
tags: [categorização, regras, regex, sync, importação]
timestamp: 2026-12-05T00:00:00Z
---

## Responsabilidade

Permitir que o usuário defina como categorizar: quando a descrição ou o
favorecido casa com o padrão, a categoria (e opcionalmente o favorecido) da
regra é sugerida antes de qualquer palpite automático (task 86).

## Dados

Tabela `categorization_rules` (schema v26,
`core/database/tables/categorization_rules.dart`):

| Coluna | Significado |
|---|---|
| `pattern` | texto ou regex (1–255) |
| `matchType` | `contains` \| `startsWith` \| `equals` \| `regex` |
| `targetField` | `description` \| `entity` |
| `transactionType` | `income` \| `expense` \| null (ambos) |
| `categoryId` | FK `categories` (cascade) |
| `entityId` | FK `entities` (set null), opcional |
| `priority` | menor = avaliada primeiro |
| `isActive` | regra ligada/desligada |

`CategorizationRulesDao` enfileira o sync (`categorization_rule`) em toda
escrita. O merge remoto (`sync_service.dart`) é last-write-wins e ignora a
regra cuja categoria ainda não existe no aparelho.

## Motor (domínio, Dart puro)

`categorization_rules/domain/usecases/apply_categorization_rules.dart`:

- `applyRules(rules, description:, entityName:, type:, allowedCategoryIds:)`
  → `RuleMatch?` — primeira regra ativa que casa, por prioridade.
- `ruleMatches` — comparação sem caixa e sem acento (`foldAndCollapse`);
  regex só sem caixa, sobre o texto original truncado em 500 caracteres.
- `validateRulePattern` / `tryCompileRuleRegex` — regex inválida nunca lança.

## Onde as regras entram

| Ponto | Como |
|---|---|
| Preditor | `predictCategoryWithSource(rules:, entityName:)` → `PredictionSource.rule`, antes dos sinais da task 83 |
| Lançamento rápido | `quick_transaction_sheet.dart` passa `activeCategorizationRulesProvider` |
| Formulário | `transaction_form_screen.dart` preenche a categoria de um lançamento novo ainda sem categoria |
| Importação PDF/OCR | `PdfImportNotifier` calcula a categoria ao abrir a revisão (mostrada como "<categoria> · regra", recalculada ao editar descrição/tipo) e grava a mesma |
| Importação OFX/CSV | `BankImportNotifier._suggestCategories` — regra, depois preditor |
| CLI `bestfin add` | `_applySuggestions` — regra (confiança alta), depois o preditor |
| TUI | importação de PDF sem categoria fixa e "Importar extrato" aplicam as regras |
| Backup JSON | chave `categorization_rules` exportada e restaurada (opcional em backups antigos) |

## UI

`CategorizationRulesScreen` (`/categorization-rules`): lista reordenável
(prioridade), ativar/desativar, editar (`RuleFormSheet`), excluir, "Testar"
(quantas transações existentes casam) e "Aplicar às existentes" com dupla
confirmação. Acessos: Mais › Automação, ícone na AppBar de Categorias e
"Criar regra a partir desta transação" na edição de transação.

Aplicar às existentes troca só `categoryId` (`setCategoryForTransactions`),
ignora transferências e transações divididas, e enfileira o sync.

Na TUI, "Regras de categorização" (`lib/cli/tui/screens/categorization_rules_screen.dart`)
cobre criar, editar, ativar, subir/descer, testar/aplicar e excluir.
`transactionsMatchingRule` mora no domínio (`apply_categorization_rules.dart`)
para ser usada pela GUI e pela TUI.

## Dependências

- [Categorias](categories.md), [Transações](transactions.md)
- [Inteligência On-device sem LLM](on-device-intelligence.md) — cadeia de predição
- [Sincronização](sync.md)
