# Features do BestFin

## Núcleo

* [Dashboard](dashboard.md) - Tela principal com widgets configuráveis e insights por template
* [Transações](transactions.md) - CRUD completo com double-entry, filtros, bulk e split
* [Lançamento Rápido](quick-entry.md) - Bottom sheet com sugestões estatísticas
* [Contas](accounts.md) - Gestão de contas, saldo derivado e reconciliação
* [Categorias](categories.md) - Árvore hierárquica de categorias

## Crédito & Parcelamentos

* [Cartões de Crédito](credit-cards.md) - Cartões, faturas, limite e timeline
* [Parcelamentos](installments.md) - Planos de parcelamento com wizard
* [Financiamentos](financing.md) - Financiamentos com tabela Price/SAC

## Planejamento

* [Metas](goals.md) - Metas financeiras com progresso e simulador mensal
* [Recorrências](recurring.md) - Regras recorrentes e hub de assinaturas
* [Orçamento](budgets.md) - Orçamento mensal multi-categoria com rollover
* [Prioridades de Compra](priorities.md) - Compras futuras por horizonte e prioridade
* [Investimentos](investments.md) - Portfólio de investimentos

## Análise & Relatórios

* [Relatórios](reports.md) - Sankey, waterfall, heatmap, fluxo de caixa, patrimônio líquido

## Inteligência & Automação (tudo determinístico, sem LLM no app)

* [Inteligência On-device](on-device-intelligence.md) - Categoria por palavras, recorrências, duplicatas, anomalias e insights por template
* [Regras de Categorização](categorization-rules.md) - Regras do usuário, com precedência sobre a predição
* [Importação PDF](pdf-import.md) - Parsers de extratos e OCR de comprovantes
* [Importação OFX/CSV](bank-import.md) - Extratos OFX e CSV com deduplicação
* [Busca](search.md) - Busca na lista de transações e busca global (Ctrl+K)
* [LLM (só CLI/TUI) e System One](llm.md) - Ponte opcional para `llama-server` local; o app não embarca LLM

## App & Engajamento

* [Gamificação](gamification.md) - Streaks de lançamento e badges
* [Backup & Export](backup.md) - CSV, JSON, PDF e importação
* [Segurança](security.md) - Biometria, PIN e lock overlay
* [Sincronização](sync.md) - Serverless via relays Nostr com criptografia E2E
* [Onboarding & Tutorial](onboarding.md) - Wizard de 6 steps + coach marks
* [TUI/CLI](tui.md) - `bestfin tui/add/sync/syncd/pair/keygen` no terminal
