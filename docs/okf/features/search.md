---
type: Feature
title: Busca
description: Busca textual na lista de transações, filtros lembrados e salvos, e busca global do app (Ctrl+K).
tags: [busca, filtros, transações, navegação, atalho]
timestamp: 2026-12-05T00:00:00Z
---

## Responsabilidade

Encontrar lançamentos por texto ou valor e navegar para qualquer parte do app
a partir de um único campo (task 85).

## Busca na lista de transações

| Peça | Arquivo | Regra |
|---|---|---|
| Filtro | `transactions/presentation/providers/transactions_provider.dart` | `TransactionFilters.query`; `isEmpty` inclui o texto, `isEmptyIgnoringQuery` não |
| Use case | `transactions/domain/usecases/get_transactions.dart` | `query` → `watchTransactionsWithFilters(searchText:)` |
| SQL | `transaction_repository.dart` (`_textSearchFilter`) | descrição, notas, favorecido e categoria, sem caixa/acento; valor quando numérico |
| Dobra de texto | `core/utils/text_fold.dart` | `foldText`/`foldAndCollapse` + `kDiacriticFoldMap` |
| Valor | `transactions/domain/usecases/parse_amount_query.dart` | `45,90` → 4590; `4590` → 459000 e 4590 |
| UI | `transactions/presentation/widgets/transaction_filters.dart` | campo com debounce de 300 ms, botão limpar, chip de busca ativa |

O texto do usuário entra no SQL só como parâmetro do `LIKE` (com `%`, `_` e
`\` escapados). A remoção de acentos é feita no SQLite com `replace()`
aninhado sobre constantes, porque o `lower()` do SQLite só cobre ASCII.

## Filtros lembrados e salvos

`TransactionFiltersStorage` (`transactions/data/`) grava em
`shared_preferences`:

- `transactions_filters_last_v1` — último conjunto de filtros, **sem** o
  texto. Restaurado por `TransactionFiltersNotifier` ao iniciar, a menos que
  os filtros já tenham sido alterados na sessão.
- `transactions_filters_saved_v1` — lista de `SavedTransactionFilter`
  (`id`, `name`, `filters`), até 30. Gerenciada por
  `savedTransactionFiltersProvider` e pelo chip "Salvos" da barra de filtros.

A leitura é tolerante: JSON inválido ou campo de tipo errado vira "sem filtro".

## Busca global

| Peça | Arquivo |
|---|---|
| Tela | `search/presentation/screens/global_search_screen.dart` — rota `/search` |
| Catálogo de telas | `search/presentation/providers/global_search_provider.dart` (`kSearchDestinations`, reaproveita `NavShortcut`) |
| Casamento | `search/domain/usecases/search_matcher.dart` (`searchMatches`, `rankByPrefix`) |
| Atalho | `search/presentation/widgets/global_search_shortcut.dart` |

Resultados: transações (até 30, via `searchText`), contas, cartões,
categorias e telas/atalhos. Tocar navega: transação abre a edição
(`/transaction/edit` no compacto; `transactionFormModalProvider` em telas
largas; bloco agrupado → `/transaction/group/:id`), conta/cartão abrem o
detalhe, categoria filtra a lista de transações.

**Ctrl+K / ⌘K** (só desktop): `GlobalSearchShortcut` registra um handler no
`HardwareKeyboard`, então funciona sem foco e com rotas empilhadas. Envolve o
`ResponsiveNavigation` em `core/shell/app_shell.dart`. No mobile a entrada é
Mais › Automação › Buscar, botão "Buscar" no cabeçalho do Início e item
"Buscar" na barra lateral (expandida e recolhida).

## Dependências

- [Transações](transactions.md) — repositório, filtros e formulário
- [Contas](accounts.md), [Categorias](categories.md), [Cartões](credit-cards.md)
