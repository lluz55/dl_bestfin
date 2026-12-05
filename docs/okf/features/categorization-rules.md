---
type: Feature
title: Regras de Categorização
description: Regras do usuário (texto ou regex sobre descrição/favorecido) com precedência sobre a predição estatística de categoria.
tags: [categorização, regras, regex, sync, importação]
timestamp: 2026-11-29T00:00:00Z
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
| Importação PDF/OCR | `PdfImportNotifier.commitImport` aplica a categoria ao gravar |
| Importação OFX/CSV | `BankImportNotifier._suggestCategories` — regra, depois preditor |

## UI

`CategorizationRulesScreen` (`/categorization-rules`): lista reordenável
(prioridade), ativar/desativar, editar (`RuleFormSheet`), excluir, "Testar"
(quantas transações existentes casam) e "Aplicar às existentes" com dupla
confirmação. Acessos: Mais › Automação, ícone na AppBar de Categorias e
"Criar regra a partir desta transação" na edição de transação.

Aplicar às existentes troca só `categoryId` (`setCategoryForTransactions`),
ignora transferências e transações divididas, e enfileira o sync.

## Dependências

- [Categorias](categories.md), [Transações](transactions.md)
- [Inteligência On-device sem LLM](on-device-intelligence.md) — cadeia de predição
- [Sincronização](sync.md)
