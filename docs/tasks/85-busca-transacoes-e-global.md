---
type: Task
id: "85"
title: "Busca de transações (texto), filtros salvos e busca global"
description: "Campo de busca textual na lista de transações (descrição, notas, favorecido, categoria e valor), persistência do último conjunto de filtros, filtros salvos nomeados e uma busca global (/search, Ctrl+K no desktop) por transações, contas, cartões, categorias e telas."
tags: [feature, transações, busca, filtros, navegação]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 15/16
---

## 1. Objetivo

Encontrar um lançamento sem rolar a lista: buscar por texto ou valor, lembrar
os filtros entre sessões, guardar combinações de filtros com um nome e ter um
ponto único de busca para o app inteiro.

## 2. Decisões

- **SQL tipado.** O filtro é montado com a API do Drift em
  `TransactionRepositoryImpl._textSearchFilter`. O texto do usuário entra só
  como parâmetro do `LIKE` (com `%`, `_` e `\` escapados); nada é concatenado.
- **Sem acento e sem caixa.** O SQLite não remove acentos e seu `lower()` só
  cobre ASCII. As colunas são dobradas com `lower(replace(replace(...)))`
  sobre pares constantes (`kDiacriticFoldMap`, `core/utils/text_fold.dart`),
  a mesma dobra que `foldText` aplica ao termo.
- **Valor.** `amountSearchCandidates` (puro) converte o termo em centavos:
  `45,90` → 4590; `4590` → 459000 **e** 4590. Casa com `entries.amount`
  (subconsulta) ou `transactions.rawAmount` (cartão).
- **Texto não é persistido.** O último conjunto de filtros vai para
  `shared_preferences` sem o `query`; filtros salvos também não o guardam.
- **Ctrl+K autocontido.** `GlobalSearchShortcut` usa um handler do
  `HardwareKeyboard` (funciona sem foco e com rotas empilhadas) e envolve o
  `ResponsiveNavigation` em `core/shell/app_shell.dart` — única edição no shell.

## 3. Subtarefas

### Busca na lista
- [x] `query` em `TransactionFilters` (`copyWith`, `clearQuery`, `isEmpty`, `isEmptyIgnoringQuery`, `hasQuery`)
- [x] `GetTransactions(query:)` → `watchTransactionsWithFilters(searchText:)`
- [x] Filtro SQL: descrição, notas, nome do favorecido, nome da categoria (sem caixa/acento) e valor
- [x] Campo de busca no `TransactionFiltersWidget` com debounce de 300 ms e botão de limpar
- [x] Chip de busca ativa na barra de filtros (remove o texto ao tocar no X)

### Persistência e filtros salvos
- [x] `TransactionFiltersStorage` (`shared_preferences`, JSON tolerante a dados inválidos)
- [x] Restaurar o último conjunto de filtros (exceto texto) ao abrir o app
- [x] Filtros salvos nomeados: salvar o conjunto atual, aplicar e excluir (chip "Salvos")

### Busca global
- [x] `searchMatches`/`rankByPrefix` (puros) e catálogo `kSearchDestinations`
- [x] `GlobalSearchScreen` em `/search`: transações, contas, cartões, categorias, telas e atalhos
- [x] Abrir transação pelo padrão atual (`/transaction/edit` no compacto; `transactionFormModalProvider` em telas largas)
- [x] Atalho Ctrl+K (⌘K) no desktop via `GlobalSearchShortcut`
- [x] Ponto de entrada em Mais › Automação › Buscar

### Pendências
- [x] Testes: `amountSearchCandidates` e `searchMatches` (`search_text_test`), repositório com `searchText` (`transaction_search_test`), `TransactionFilters` JSON, persistência e filtros salvos (`transaction_filters_test`), widget do campo de busca com debounce (`transaction_search_field_test`)
- [ ] Validação manual em Android e Linux — depende do dono
- [x] Busca visível: botão "Buscar" no cabeçalho do Início e item "Buscar" na barra lateral (expandida e recolhida), além do Ctrl+K

## 4. Arquivos

- `lib/core/utils/text_fold.dart`
- `lib/features/transactions/domain/usecases/parse_amount_query.dart`
- `lib/features/transactions/data/transaction_filters_storage.dart`
- `lib/features/transactions/data/repositories/transaction_repository.dart`
- `lib/features/transactions/presentation/providers/transactions_provider.dart`
- `lib/features/transactions/presentation/widgets/transaction_filters.dart`
- `lib/features/search/` (domain/usecases, presentation/providers, screens, widgets)
- `lib/core/router/app_router.dart` (rota `/search`), `lib/core/shell/app_shell.dart`

Conceito OKF: [Busca](../okf/features/search.md).
