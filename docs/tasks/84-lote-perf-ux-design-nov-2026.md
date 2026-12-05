---
type: Task
id: 84
title: "Lote de performance, UX e design (nov/2026)"
description: "Rebuilds mais baratos (tile, tema, banners, dashboard lazy), fontes empacotadas, startup mais curto, exclusão com Desfazer, troca de período sem spinner, rotas robustas sem `extra`, skeletons, um único selo no tile e acessibilidade."
tags: [performance, ux, design, acessibilidade, dashboard, transacoes, tema]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 21/22
---

## Descrição

Lote de melhorias sem mudança de schema nem de regra de negócio. Fora de
escopo (ficam com outra tarefa): busca de transações, regras de categorização,
importação OFX/CSV, persistência de filtros/filtros salvos e o janelamento SQL
do dashboard.

Testes ficaram deliberadamente para depois de todas as implementações — ver
"Validação".

## Itens

### Performance

- [x] P1. `TransactionTile` deixa de observar a lista inteira de contas e
  categorias: novos `activeAccountsByIdProvider`
  (`accounts_provider.dart`) e `allFlatCategoriesByIdProvider`
  (`categories_provider.dart`, do qual `allFlatCategoriesProvider` passou a
  derivar); o tile usa `select` (tipo da conta, nomes das contas da
  transferência, record com ícone/cor da categoria).
- [x] P2. `AppTheme.build` memoizado por `ColorScheme` (cache de 4 temas);
  `AppTypography.textTheme`/`monospace` viraram `static final`. Banners de
  sync/atualização extraídos para `AppBannersOverlay`
  (`lib/core/shell/app_banners_overlay.dart`) — `BestFinApp` não faz mais
  `setState`.
- [x] P3. Inter (400/500/600/700/800) e Fira Code (500) empacotadas em
  `assets/google_fonts/` com as licenças OFL (registradas no
  `LicenseRegistry`); `GoogleFonts.config.allowRuntimeFetching = false`.
- [x] P4. Startup: leituras de estado inicial em paralelo (`.wait`) e
  `initializeNotifications` adiada para o pós-frame via
  `ensureNotificationsInitialized` (reconciliação de lembretes, timer de
  lembretes vencidos e `getNotificationAppLaunchDetails` aguardam esse future).
- [x] P5. `MCPToolkitBinding` só em `kDebugMode`.
- [x] P6. Dashboard: layout compacto em `SliverList.builder` (lazy), layout
  médio mantém `DashboardGrid`; gráficos em `RepaintBoundary`;
  `dashboardPeriodProvider` lido uma vez e passado a `_buildWidget`; animação
  de entrada só na primeira exibição.

### UX

- [x] U1. Exclusão com "Desfazer" (adiada, sem apagar/reinserir):
  `pendingTransactionDeletionProvider` + `visibleGroupedTransactionsProvider`
  (`pending_deletion_provider.dart`), `deleteTransactionsWithUndo` e
  `showDeleteTransactionSheet(allowUndo: true)`. Ativo na exclusão em massa e
  na exclusão simples a partir da lista de Transações e das "Últimas
  transações" da Home. Parcelas/recorrências, formulário de edição e detalhe
  da conta seguem com exclusão imediata.
- [x] U2. Troca de período na Home mantém os dados anteriores
  (`skipLoadingOnReload`) com barra de progresso fina no header fixo.
- [x] U3. Pull-to-refresh da lista aguarda `filteredTransactionsProvider.future`.
- [x] U4. Rotas com `state.extra`: `/transaction/edit?id=...` carrega via
  `TransactionEditLoaderScreen`; demais rotas redirecionam para a lista
  correspondente quando o `extra` é nulo/de outro tipo (`_requireExtra<T>`).
- [x] U5. Erro do dashboard com "Detalhes técnicos" expansível e "Copiar
  detalhes" (`describeErrorForUser` remove caminhos de arquivo).

### Design

- [x] D1. Um único selo (20px) sobre o ícone do tile, por prioridade
  atrasada > agendada > cartão > recorrente > vale; demais atributos na linha
  de subtítulo. `GroupedTransactionTile` alinhado. OKF
  `features/transactions.md` atualizado.
- [x] D2. Estilos ad-hoc removidos dos banners e dos tiles (`textTheme`,
  `context.shapes`).
- [x] D3. `dashboard_screen.dart` tipado com `DashboardData` (sem `dynamic`).
- [x] D4. `ShowcaseScreen` movida para
  `lib/core/theme/showcase/showcase_screen.dart` (não há rota que a use).
- [x] D5. Skeletons (`lib/core/widgets/skeleton.dart`) no carregamento
  inicial do dashboard e da lista de transações.
- [x] D6. Acessibilidade: rótulo semântico único nos tiles, tooltips nos
  selos/atributos, `Semantics` nos botões só-ícone e indicadores do header do
  dashboard, banners como região viva, resumo textual dos gráficos
  (`chart_semantics.dart`).

## Checklist

- [x] Implementação dos itens P1–P6, U1–U5, D1–D6.
- [x] `nix develop -c flutter analyze` sem erros e sem avisos novos nos
  arquivos tocados.
- [x] OKF `docs/okf/features/transactions.md` atualizado.
- [x] Testes (unitários/widget) dos itens novos: provider de exclusão
  pendente (`pending_deletion_provider_test`), `describeErrorForUser`
  (`search_text_test`), resumos de `chart_semantics.dart`
  (`chart_semantics_test`), prioridade do selo do tile
  (`transaction_tile_badge_test`), redirects de rota sem `extra`
  (`extra_redirect_test`, via `extraRedirect`), cache do `AppTheme`
  (`app_theme_cache_test`).
- [ ] Verificação manual em aparelho (Android e Linux): fontes empacotadas
  renderizando sem rede, notificação abrindo o app frio, "Desfazer" com o app
  indo para segundo plano, rolagem do dashboard compacto, leitor de tela.

## Validação

`flutter test` **não** foi executado nesta etapa (decisão do lote: testes
depois de todas as implementações). Nada aqui foi exercitado em runtime — só
análise estática.
