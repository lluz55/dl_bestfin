---
type: Task
title: "Melhorias pós-revisão (nov/2026) — refatoração, segurança (lote 2) e ajustes menores"
description: "Quebra do sync_service e do dashboard_screen sem mudar comportamento, pendências de segurança do lote 2 da tarefa 81 (PIN sem biometria, confirmação ao trocar identidade, updatedAt em installment_plans, CI, caminho do banco do syncd, proposta de banco cifrado no desktop) e limpeza de lints dos scripts e helper de teste de migração."
tags: [refactor, sync, dashboard, seguranca, pin, ci, drift, migration, syncd]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 0/18
---

## Descrição

Continuação da tarefa 81 ([[81-correcoes-revisao-nov-2026]]): os itens que
ficaram "fora de escopo / lote 2" e duas refatorações de arquivos grandes
apontadas na revisão. Cada subitem é um commit separado na branch
`chore/melhorias-revisao`.

## Itens

### 3. Refatorar arquivos grandes (sem mudar comportamento)

- `lib/features/sync/data/services/sync_service.dart`: os `_merge*FromRemote`
  viram mergers por entidade em `lib/features/sync/data/mergers/`, com a ordem
  de aplicação numa tabela única e explícita (`sync_merge_order.dart`),
  documentando a ordem e o motivo (FKs). API pública do `SyncService` igual.
- `lib/features/dashboard/dashboard_screen.dart`: widgets por seção em
  `presentation/widgets/`; cálculos que estavam no `build` (saudação,
  indicador de sync, filtro de exclusões pendentes) vão para domínio/providers.

### 4. Segurança (lote 2 da tarefa 81)

- Bloqueio por PIN sem biometria (desktop Linux, aparelhos sem sensor).
- Confirmação explícita ao trocar a identidade de sync.
- `updatedAt` em `installment_plans` (schema v27) + LWW no merge de sync,
  compatível com payloads antigos sem o campo.
- CI em `pull_request`/push para `master` (`.github/workflows/ci.yml`).
- Caminho do banco do `syncd`.
- Proposta (não implementada) de banco cifrado no desktop.

### 5. Menores

- `scripts/`: `avoid_print` e demais infos do `publish_update.dart`.
- Helper reutilizável para testes de migração Drift.

## Checklist

- [x] 3a. Mergers por entidade + tabela de prioridade única documentada.
- [x] 3a. `SyncService` com a mesma API pública; testes de sync passam sem mudar asserts.
- [x] 3b. `dashboard_screen.dart` quebrado em widgets por seção.
- [x] 3b. Cálculos fora do `build` (domínio/providers); testes de dashboard passam sem mudar asserts.
- [x] 4a. Bloqueio por PIN funciona sem `local_auth` (fallback PIN de 4 dígitos).
- [x] 4a. Configurações oferecem o bloqueio por PIN quando não há biometria.
- [x] 4b. Diálogo de confirmação antes de trocar a identidade de sync.
- [ ] 4c. Coluna `installment_plans.updated_at` + migração v27.
- [ ] 4c. Teste de migração v26 → v27.
- [ ] 4c. Merge de sync usa `updated_at` (LWW) com fallback para payload antigo.
- [ ] 4d. `.github/workflows/ci.yml` com analyze + test via `nix develop .#ci -c`.
- [ ] 4e. Caminho do banco do `syncd` investigado e corrigido/documentado.
- [ ] 4f. Proposta de banco cifrado no desktop escrita (abaixo).
- [ ] 5a. `scripts/` sem `avoid_print`/`unintended_html_in_doc_comment`/`use_null_aware_elements`.
- [ ] 5b. Helper de teste de migração reutilizável.
- [ ] 5b. Teste da migração nova usa o helper.
- [ ] `nix develop -c flutter analyze` sem aumento de issues em relação ao baseline.
- [ ] `nix develop -c flutter test` completo.

## Validação

```bash
nix develop -c dart run build_runner build --delete-conflicting-outputs
nix develop -c flutter analyze
nix develop -c flutter test
```
