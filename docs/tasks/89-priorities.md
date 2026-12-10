---
type: Task
id: "89"
title: "Prioridades de compra (curto/médio/longo prazo)"
status: done
priority: medium
tags: [prioridades, compras, planejamento, lembretes, sync]
timestamp: 2026-11-02T23:45:00Z
---

# Tarefa 89 — Prioridades de compra

**Fase:** Planejamento
**Prioridade:** 🟡 Média
**Pré-requisitos:** nenhum
**Relacionado:** [Metas](../../docs/okf/features/goals.md),
[Transações](../../docs/okf/features/transactions.md),
[Sync](../../docs/okf/features/sync.md)

## Decisões de implementação

- Item de prioridade = desejo de compra futuro; **não** é transação.
- Horizonte **manual** (curto/médio/longo). Na criação, ao escolher a data,
  o formulário sugere o horizonte enquanto o usuário não tocou no seletor
  (flag apenas de sessão; nada persistido).
- Valor estimado é uma **faixa** (`estimatedMin`/`estimatedMax`, centavos,
  ambos opcionais; se ambos existirem `min <= max`). UI usa dois `AmountInput`
  com toggle "sem valor" por campo (o widget exige `int`, então o toggle
  controla se o campo participa do patch).
- Prioridade 1–5 + `sortOrder` para desempate. `sortOrder` inicial =
  `MAX(sortOrder)+1` dentro do mesmo nível de prioridade.
- Ordenações: prioridade, data estimada, valor estimado (asc/desc).
  Escolha persistida em `shared_preferences` e lida no boot.
- Lembrete por item com fallback para a config global; respeita também o
  toggle global `kRemindersEnabledKey`. Hora canônica 09:00 local.
- "Marcar como comprado" oferece lançar despesa pelo **fluxo atual**
  (`/transaction/new`).
- Sync E2E completo (`entityType: 'priority'`); lembretes ficam fora do sync
  (device-local).
- Providers no estilo legado (Provider/StreamProvider/NotifierProvider),
  consistente com `goals_provider.dart` e `budgets_provider.dart`. O projeto
  não usa `@riverpod` em nenhum arquivo de `lib/` (desvio consciente do
  AGENTS.md §4.1.2, registrado aqui).

## 1. Domínio e banco

`Priorities` (tabela `priorities`, `@DataClassName('PurchasePriority')` para
evitar colisão com `enum Priority` do `flutter_local_notifications`):

| Campo | Tipo | Regra |
|---|---|---|
| `id` | text | UUID v4 |
| `name` | text | 1–120 chars |
| `notes` | text nullable | livre |
| `estimatedMin` | int nullable | centavos, ≥ 0 |
| `estimatedMax` | int nullable | centavos, ≥ `estimatedMin` |
| `horizon` | text | `short` \| `medium` \| `long` |
| `priority` | int | 1–5 (1 = mais alta) |
| `sortOrder` | int | posição manual no bucket |
| `targetDate` | dateTime nullable | data estimada |
| `status` | text | `planned` \| `purchased` \| `archived` |
| `accountId` | text nullable | FK accounts `setNull` |
| `color` / `icon` | text nullable | tokens visuais |
| `reminderLeadTimeMinutes` | int nullable | null = usar global |
| `createdAt` / `updatedAt` | dateTime | defaults |

Auxiliares:
- `PriorityCategories` (`priority_categories`, PK composta, FKs cascade).
- `PriorityReminders` (`priority_reminders`, PK `priorityId`, FK cascade):
  `notificationId`, `targetDate` snapshot, `leadTimeMinutes`, `scheduledFor`,
  `firedAt`, `createdAt`, `updatedAt`.

Índices: `priorities_status_idx`, `priorities_target_date_idx`,
`priority_categories_priority_idx`, `priority_reminders_scheduled_idx`.

Enums de domínio com `fromString` + `orElse`:
`PriorityHorizon`, `PriorityStatus`.

Regras de domínio:
- Sugestão de horizonte: ≤ 3 meses → curto; 3–12 → médio; > 12 → longo.
- `valueForSorting`: média arredondada de min/max; se só um valor, usa esse;
  sem valor → null (vai ao fim).
- `isOverdue`: `status == planned && targetDate < hoje`.
- `daysUntilTarget`, labels PT-BR.

## 2. Migration

- `schemaVersion` 25 → 26.
- `onUpgrade (from < 26)`: `createTable(priorities)` →
  `createTable(priorityCategories)` → `createTable(priorityReminders)` e
  `createIndex` explícito para cada `@TableIndex` (createTable não cria
  índices).
- Registrar tabelas em `@DriftDatabase(tables:)` e DAOs em `daos:`.
- Rodar `build_runner`.

## 3. Dados

- `PrioritiesDao` (`lib/core/database/daos/priorities_dao.dart`):
  - watches: todas, por status, por horizonte, byId;
  - insert (calcula `sortOrder` MAX+1 no bucket), update, patch, delete;
  - `setPriorityCategories` / `getPriorityCategoryIds`;
  - `reorderBucket(priority, orderedIds)`: batch de `sortOrder`;
  - `_enqueuePrioritySync` (insert/update/delete), no padrão de `goals_dao`.
- `PriorityRepository` + `PriorityModel`
  (`lib/features/priorities/domain/models/purchase_priority.dart`).
- `PriorityRemindersDao`: upsert, findByPriorityId, markFired, findDue,
  deleteByPriorityId (retorna a linha para cancelamento do SO).

## 4. Lembretes

`PriorityReminderScheduler` em `lib/core/notifications/`:
- Canal Android próprio `purchase_priorities`; reusa
  `notificationsPlugin`/`initializeNotifications`.
- `computeScheduledFor(targetDate, leadMinutes)` **puro** (hora 09:00 local)
  para testabilidade.
- `scheduleOne`, `cancelOne`, `reconcileAll`, `fireDue`.
- `notificationId = 0x40000000 | (priorityId.hashCode & 0x3fffffff)`
  (faixa disjunta dos lembretes de transação).
- Respeita `kRemindersEnabledKey`.
- Cancelar no SO **antes** de deletar a prioridade (inclusive delete vindo do
  sync).
- `lib/core/notifications/priority_reminder_provider.dart` com
  `priorityReminderReconcileProvider`.
- `main.dart`: reconcile no postFrame de startup e `fireDue()` no timer de
  1 minuto; `_handleNotificationTap` faz branch `priority:<id>` →
  `context.push('/priorities/<id>')`.

## 5. UI

Rotas no `ShellRoute` de detalhe:
- `/priorities` → `PrioritiesListScreen`
- `/priorities/new` → `PriorityFormScreen`
- `/priorities/edit` → `PriorityFormScreen(existing: extra)`
- `/priorities/:id` → `PriorityDetailScreen`

Menu **Mais › Planejamento** (`isGrid: true`): item `Prioridades`,
`route: '/priorities'` **e** `buildScreen: () => const PrioritiesListScreen()`,
ícone `Icons.playlist_add_check_rounded`.

Lista:
- Chips de horizonte (Todas/Curto/Médio/Longo) + filtro de status no menu.
- Dropdown de ordenação (prioridade/data/valor, asc/desc), persistido.
- Lista agrupada por nível de prioridade quando ordenação = prioridade.
  `ReorderableListView` com headers não arrastáveis; drag só atualiza
  `sortOrder` **dentro do mesmo bucket** (tentativa de cruzar bucket é
  rejeitada com SnackBar).
- Card: nome, faixa, badge de horizonte, prioridade, data + prazo relativo /
  atrasado, ícone de lembrete.
- Estado vazio + CTA; AppBar com ação nova.

Formulário:
- Nome, notas, faixa (2 `AmountInput` + toggles "sem valor"), horizonte
  (`SegmentedButton`), prioridade (1–5), data, antecedência (dropdown com
  "Usar padrão (X dias)" + 0/1/2/3/7 dias), conta (`AccountSelector`),
  categorias (`CategoryMultiSelectButton` via
  `allFlatCategoriesProvider`), cor/ícone.
- Validação: nome obrigatório; min ≤ max; data passada só permitida em edição.

Detalhe:
- Resumo + ações Editar/Excluir/Comprar.
- Comprar abre modal:
  1. "Só marcar como comprado" → `status = purchased`;
  2. "Marcar e lançar despesa" → marca e abre `/transaction/new` com
     `TransactionModel` pré-preenchido: `id: ''` (garante modo criação),
     `description: name`, `type: expense`, `date: now`,
     `isCompleted: true`, `accountId` resolvido (item → conta única → conta
     padrão), `categoryId` = primeira categoria do item, valor = média
     arredondada.
     - Opção 2 desabilitada se não houver valor > 0 ou conta resolvível.

## 6. Sync E2E

- `entityType: 'priority'` em `_isSupportedEntity`.
- Backfill: adicionar loop de prioridades em `_ensureBackfill` (o método real
  é esse; não existe `_exportSnapshot`).
- Pull: `PriorityMerger` (`sync/data/mergers/priority_merger.dart`, nível 1 de `kSyncMergeOrder`):
  - last-write-wins por `updatedAt`;
  - `is_deleted` → ler lembrete, cancelar notificação no SO e deletar;
  - FKs via `_fkOrNull`; categorias via batch cru (sem enqueue).
- `_mergePriority` rank: 1 (junto de goal/budget).
- Payload **não** inclui `priority_reminders`.
- Export/import JSON de backup: incluir `priorities` +
  `priority_categories` (reminders ficam de fora). Import: limpar as duas
  tabelas na ordem reversa e reinserir após categorias/contas.

## 7. Validação

- `nix develop -c dart run build_runner build --delete-conflicting-outputs`
- `nix develop -c flutter analyze`
- `nix develop -c flutter test`
- Novos testes:
  - `test/features/priorities/priority_model_test.dart` — horizonte sugerido,
    validação de faixa, `valueForSorting`, overdue, labels, `fromString`.
  - `test/features/priorities/priority_sort_test.dart` — comparadores.
  - `test/database/priorities_dao_test.dart` — CRUD, categorias, reorder,
    `sortOrder` inicial.
  - `test/core/priority_reminder_scheduler_test.dart` — `computeScheduledFor`
    puro (fallback global, hora 09:00), sem plugin nativo.
- Sem `drift_schemas/`: upgrade 25→26 só validado por `onCreate` em memória +
  checklist manual documentado no arquivo da tarefa.

## 8. Documentação

- `docs/okf/features/priorities.md`.
- Link em `docs/okf/index.md` (Features).
- Linha 81 em `docs/tasks/index.md`.

## Fora de escopo

- Widget no dashboard.
- Snooze de notificação.
- Anexos/fotos/links.
- Conversão prioridade → meta.
- Backup dos lembretes (device-local).

## Checklist

- [x] Tabelas `priorities`, `priority_categories`, `priority_reminders` +
      índices e migration 25→26
- [x] `PrioritiesDao` / `PriorityRemindersDao` / `PriorityRepository` /
      `PriorityModel`
- [x] Providers, filtros persistidos e ordenações (prioridade/data/valor)
- [x] Lembretes por item com fallback global, faixa de ids disjunta e tap
      roteando para o detalhe
- [x] Telas: lista (chips, filtro, drag por bucket), formulário e detalhe
- [x] Fluxo "marcar como comprado" com lançamento opcional pelo formulário de
      transação
- [x] Sync E2E (`priority`) e export/import JSON de backup
- [x] `flutter analyze` sem erros nem warnings novos
- [x] `flutter test` — 21 testes novos passando; 4 falhas de
      `backup_database_test.dart` são pré-existentes no master (confirmado
      rodando a mesma suíte no worktree principal)
- [x] Documentação OKF + índice de tarefas

### Verificação manual pendente (upgrade de schema)

Não existe `drift_schemas/`, então o caminho `from < 26` não é exercitado por
testes. Antes do release, instalar a build anterior com dados, atualizar para
esta versão e abrir o app: as três tabelas novas devem existir e os dados
antigos permanecer intactos.
