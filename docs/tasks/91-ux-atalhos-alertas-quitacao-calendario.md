---
type: Task
title: "UX de lançamento, alertas, quitação de dívidas e calendário"
description: "Lote dez/2026: ação Marcar como pago na notificação, atalhos do ícone, sugestões em lote, alertas de assinatura, simulador de quitação, calendário financeiro e alertas configuráveis."
tags: [ux, notificacoes, financiamentos, recorrencias, orcamento, calendario]
timestamp: 2026-12-10T00:00:00Z
---

# 91 — UX de lançamento, alertas, quitação e calendário

## Lançamento (dia a dia)
- [x] Ação **Marcar como pago** nos lembretes de transação agendada (Android
      abre o app e conclui; Linux via `LinuxNotificationAction`) —
      `notification_service.dart` (`kMarkPaidActionId`, payload `markpaid:<id>`),
      `reminder_scheduler.dart`, `main.dart`.
- [x] Atalhos do ícone do app (Android, `quick_actions`): Nova despesa, Nova
      receita, Importar comprovante — `core/shell/app_shortcuts.dart`.
- [x] Sugestões: modo de seleção em lote (confirmar/descartar selecionadas) —
      `review_queue_screen.dart`.

## Funcionalidades
- [x] Alertas de assinatura: aumento de preço (≥5% e ≥R$1 sobre a mediana) e
      cobrança duplicada (mesmo valor em ≤5 dias), com dispensa —
      `recurring/domain/usecases/detect_subscription_changes.dart`, seção
      "Atenção" no Hub de Assinaturas.
- [x] Simulador de quitação (avalanche × bola de neve, aporte extra) —
      `financing/domain/services/debt_payoff_simulator.dart`, rota
      `/financing/payoff` (botão na lista de financiamentos).
- [x] Calendário financeiro (transações, pendências e vencimentos de fatura
      por dia) — `cashflow/domain/financial_calendar.dart`, rota `/calendar`,
      item em Mais › Planejamento.
- [x] Alertas configuráveis: orçamento atingindo X% / estourado e saldo
      projetado negativo em N dias, notificados uma vez por evento —
      `budgets/domain/financial_alerts.dart`,
      `core/notifications/financial_alerts_service.dart`, Configurações ›
      Notificações. Avaliados na abertura e ao voltar do background.
- [ ] Verificação manual em dispositivo (ação da notificação com app fechado,
      atalhos do launcher, notificação de alerta).

## Fora deste lote
Tags livres, anexos em transações e desfazer consistente exigem schema v29 e
mudança no payload de sync — ficam para uma tarefa própria.
