# Tarefa 27 — Insights via Template NLG (sem LLM)

> **Absorvida pela tarefa 83** (`docs/tasks/83-inteligencia-on-device-sem-llm.md`,
> itens D e E da Fase 4). Este arquivo fica como registro histórico: os
> caminhos abaixo foram corrigidos para os arquivos que existem hoje e a
> implementação canônica vive na tarefa 83.

**Fase:** 4 — AI & Sync
**Status:** ✅ Absorvida pela tarefa 83
**Pré-requisitos:** 18-ai-features, 25-ai-expansion

Descrição: Reduzir a dependência do LLM na geração de texto em linguagem natural,
substituindo-a por NLG (Natural Language Generation) baseada em templates sobre os
dados algorítmicos já computados. O LLM no app é uma camada de *fala* sobre
números determinísticos — esses números já existem sem ele.

## Contexto

Levantamento dos usos do LLM e suas alternativas sem modelo:

| Uso do LLM | Alternativa sem LLM | Status |
|---|---|---|
| Insights do período (3 frases) | Template NLG | ✅ Absorvido pela tarefa 83 |
| Narrativa de saúde financeira | `health.primaryRecommendation` (já existia) | ✅ Já recaía |
| Insights de sentimento | `sentiment.psychologicalInsights` (já existia) | ✅ Já recaía |
| Categorização | heurística + Naive Bayes | ✅ Absorvido pela tarefa 83 (item A) |
| Chat conversacional | NLU pipeline (intent + slot filling) | ⬜ Futuro |
| OCR de comprovantes | ML Kit + regex | ⬜ Tarefa 82 |

## Subtarefas

- [x] Serviço de domínio puro `InsightNlgService.generate` (primitivos → frases),
      com prioridade, limite de 3 e modo privacidade — `lib/features/dashboard/domain/insight_nlg_service.dart`.
- [x] Provider `dashboardInsightsProvider` que monta as entradas a partir dos
      providers existentes e mantém cache até o histórico mudar —
      `lib/features/dashboard/presentation/providers/dashboard_insights_provider.dart`.
- [x] Card de insight do dashboard mostra os insights reais e cai nas dicas de
      gamificação quando não há o que dizer — `lib/features/dashboard/presentation/widgets/insight_card.dart`.
- [x] Testes unitários do serviço NLG — `test/features/dashboard/insight_nlg_service_test.dart`.
- [x] Widget tests do card (com insights, fallback de gamificação e privacidade) —
      `test/features/dashboard/insight_card_test.dart`.
- [ ] Chat conversacional via NLU pipeline (intent fastText/cosseno + slots por regex) — fora do escopo da tarefa 83.
- [ ] OCR de comprovantes via extração por regras — ver tarefa 82.

## Arquivos

> Os caminhos antigos (`lib/features/ai/domain/services/insight_nlg_service.dart`,
> `lib/features/ai/presentation/providers/ai_provider.dart`,
> `lib/features/ai/presentation/screens/ai_dashboard_screen.dart` e
> `test/features/ai/insight_nlg_service_test.dart`) não existem mais: a pasta
> `lib/features/ai/` foi removida em `c3796c3` (`feat: remove AI/LLM features`).

- `lib/features/dashboard/domain/insight_nlg_service.dart` — serviço puro de NLG
- `lib/features/dashboard/domain/detect_spending_anomalies.dart` — anomalias tipadas (entrada do NLG)
- `lib/features/recurring/domain/usecases/discover_recurring.dart` — recorrências pendentes (entrada do NLG)
- `lib/features/dashboard/presentation/providers/dashboard_insights_provider.dart` — `dashboardInsightsProvider`
- `lib/features/dashboard/presentation/widgets/insight_card.dart` — card do dashboard (insights + fallback)
- `test/features/dashboard/insight_nlg_service_test.dart` — testes do serviço
- `test/features/dashboard/insight_card_test.dart` — widget tests do card

## Aceitação

- O card de insight do dashboard mostra até três insights reais mesmo sem nenhum
  modelo LLM carregado
- Tocar em um insight navega para a categoria, o orçamento ou a lista de
  recorrências correspondente
- Sem insights, o card mantém as dicas de gamificação de antes
- Valores monetários respeitam o modo privacidade
- Texto determinístico, sem alucinação, on-device, custo zero
