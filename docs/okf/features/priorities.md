---
type: Feature
title: Prioridades de Compra
description: Lista de compras futuras dividida em curto, médio e longo prazo, com faixa de valor, prioridade, ordenações e lembretes.
tags: [prioridades, compras, planejamento, lembretes, sync]
timestamp: 2026-11-02T23:45:00Z
---

## Responsabilidade

Permite planejar compras futuras antes de virarem transações. Cada item tem
horizonte (curto/médio/longo), prioridade 1–5, faixa de valor estimado, data
prevista, conta/categorias opcionais e lembrete próprio.

## Modelo

`PriorityModel` — `lib/features/priorities/domain/models/purchase_priority.dart`

- `PriorityHorizon` — `short` (≤ 3 meses), `medium` (3–12), `long` (> 12).
  Manual; ao escolher a data o formulário sugere o horizonte enquanto o
  usuário não tocar no seletor.
- `PriorityStatus` — `planned`, `purchased`, `archived`.
- `PrioritySort` — `priority`, `targetDate`, `estimatedValue`.
- `valueForSorting` = média arredondada da faixa; nulos vão ao fim.

Tabelas (`@DataClassName('PurchasePriority')` evita colisão com `enum
Priority` do `flutter_local_notifications`):

| Tabela | Arquivo | Papel |
|---|---|---|
| `priorities` | `lib/core/database/tables/priorities.dart` | item principal |
| `priority_categories` | `lib/core/database/tables/priority_categories.dart` | pivô N:N |
| `priority_reminders` | `lib/core/database/tables/priority_reminders.dart` | agendamento device-local |

## Ordenação

`sortPriorities()` em
`lib/features/priorities/domain/usecases/sort_priorities.dart`:

- prioridade: 1 primeiro, desempate por `sortOrder`, depois nome;
- data/valor: asc/desc com nulos sempre no fim.

`sortOrder` é inicializado em `MAX+1` dentro do bucket de prioridade. O drag &
drop da lista só reordena dentro do mesmo nível (cruzar nível é rejeitado).

## Lembretes

`PriorityReminderScheduler` — `lib/core/notifications/priority_reminder_scheduler.dart`

- Antecedência por item (`reminderLeadTimeMinutes`); nula usa o padrão global
  (`kReminderLeadTimeDaysKey`) e respeita `kRemindersEnabledKey`.
- Disparo às 09:00 locais da data-alvo menos a antecedência.
- Android: `zonedSchedule`; Linux/desktop: marcação em `priority_reminders` +
  varredura por minuto (`fireDue`). Reconcile no boot e após mudanças.
- Ids de notificação na faixa `0x40000000–0x7fffffff`, disjunta dos lembretes
  de transação (`0x00000000–0x3fffffff`).
- Payload `priority:<id>`; `main.dart` roteia para `/priorities/<id>`.

## Telas

| Arquivo | Propósito |
|---|---|
| `screens/priorities_list_screen.dart` | Lista com chips de horizonte, filtro de status, ordenação e drag |
| `screens/priority_form_screen.dart` | Criação/edição (faixa com toggle "sem valor", horizonte, prioridade, data, lembrete) |
| `screens/priority_detail_screen.dart` | Detalhe + marcar comprado/arquivar/excluir |
| `widgets/priority_card.dart` | Card com faixa, prazo relativo e badge de prioridade |
| `widgets/purchase_priority_dialog.dart` | Fluxo "marcar como comprado" |

## Comprar

"Marcar como comprado" oferece:

1. só marcar (`status = purchased`), cancelando o lembrete; ou
2. marcar e lançar despesa no fluxo existente (`/transaction/new`),
   pré-preenchido com nome, valor médio da faixa, conta resolvida
   (item → conta única → conta padrão), categoria e `id: ''` para abrir em
   modo criação.

## DAO e estado

- `PrioritiesDao` — `lib/core/database/daos/priorities_dao.dart` (watches,
  insert com `sortOrder`, patch, categorias, reorder, enqueue de sync).
- `PriorityRemindersDao` —
  `lib/core/database/daos/priority_reminders_dao.dart`.
- Providers legados (`Provider`/`StreamProvider`/`NotifierProvider`) em
  `presentation/providers/priorities_provider.dart`; filtros e ordenação
  persistem em `shared_preferences` e são lidos no boot.

## Sync e backup

- `entityType: 'priority'` no backfill, push, pull e delete do sync E2E;
  `priority_reminders` nunca viaja no payload.
- Pull aplica escrita crua (sem enqueue) para evitar eco; delete cancela a
  notificação local antes do cascade.
- Export/import JSON de backup inclui `priorities` + `priority_categories`.

## Dependências

- [Transações](../features/transactions.md) — lançamento opcional ao comprar.
- [Contas](../features/accounts.md) — conta prevista.
- [Categorias](../features/categories.md) — categorias vinculadas.
- [Sincronização](../features/sync.md) — entity type `priority`.
- [Segurança](../features/security.md) — valores mascarados por
  `CurrencyFormatter`.
