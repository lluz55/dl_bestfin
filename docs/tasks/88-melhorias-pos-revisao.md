---
type: Task
title: "Melhorias pós-revisão (nov/2026) — refatoração, segurança (lote 2) e ajustes menores"
description: "Quebra do sync_service e do dashboard_screen sem mudar comportamento, pendências de segurança do lote 2 da tarefa 81 (PIN sem biometria, confirmação ao trocar identidade, updatedAt em installment_plans, CI, caminho do banco do syncd, proposta de banco cifrado no desktop) e limpeza de lints dos scripts e helper de teste de migração."
tags: [refactor, sync, dashboard, seguranca, pin, ci, drift, migration, syncd]
timestamp: 2026-12-05T00:00:00Z
status: completed
progress: 18/18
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

## Proposta: banco em texto puro no desktop (decisão do dono do projeto)

**Hoje.** `DbEncryption` (`lib/core/database/db_encryption.dart`) já cifra o
banco com SQLCipher no Android/iOS (chave aleatória de 32 bytes no
Keystore/Keychain via `flutter_secure_storage`, migração não destrutiva do
texto puro, fallback para texto puro em caso de falha). No Linux o
`bestfin.sqlite` fica em texto puro em `~/Documents` (mesmo arquivo para GUI,
TUI e `bestfin sync`). O `syncd` usa um banco próprio em
`/var/lib/bestfin-syncd`, também em texto puro.

**Riscos concretos.** `~/Documents` costuma ser sincronizada por
Nextcloud/Dropbox/OneDrive e entra em backups de home inteira: o banco
completo (saldos, descrições, favorecidos) sai da máquina em claro. Outros
usuários locais dependem só das permissões do arquivo (hoje as do umask).

**Opções.**

| Opção | O que protege | Custo / risco |
|---|---|---|
| A. Manter texto puro + endurecer: `chmod 600` no banco/WAL, `700` no diretório, aviso na tela de Backup sobre pastas sincronizadas | Outros usuários locais | Não protege cópia do arquivo (nuvem, backup). Zero risco de lock-out. |
| B. SQLCipher no desktop com chave no Secret Service (libsecret), como no mobile | Cópia do arquivo isolada (nuvem, backup, disco roubado sem a sessão) | TUI por SSH, `bestfin sync` em cron e hosts sem keyring não conseguem abrir o banco; perder o keyring = perder o banco local (sync/backup mitigam). Migração já existe (`_migratePlaintextToEncrypted`). |
| C. B + fallback de chave em arquivo `0600` (`$XDG_DATA_HOME/bestfin/db.key`) e flag `--db-key-file` na CLI | Cópia do banco sem a chave (a chave fica fora de `~/Documents`, logo fora da pasta sincronizada) | Chave e banco na mesma home: não protege contra quem copia a home inteira. Precisa de UI/CLI para exportar a chave. |
| D. Chave derivada de senha do usuário (PBKDF2/Argon2) pedida na abertura | Tudo acima, inclusive cópia da home | UX: senha a cada abertura (somar ao PIN?); esquecer a senha = perder o banco local; TUI/sync headless precisam da senha. |
| E. Chave derivada da identidade de sync (HKDF do nsec, contexto `bestfin-db-v1`) | Cópia do arquivo; o `syncd` abre sem keyring (já tem o key-file) | Acopla banco e identidade: trocar de identidade exige `PRAGMA rekey`; sem sync configurado não há chave (cai em B/C). |

**Recomendação.** A já (barato, sem risco), e C como passo seguinte: mesmo
caminho de código do mobile (SQLCipher + migração existente), chave no
Secret Service quando houver e em arquivo `0600` fora de `~/Documents` quando
não houver, com `--db-key-file` para TUI/cron. Para o `syncd`, E é natural
(o daemon já recebe o key-file), mas pode ficar para depois — o banco dele
está em `/var/lib` com `0700` e só guarda o que já está nos relays cifrado.
D só se o objetivo for proteger contra cópia da home inteira.

**Perguntas para decidir:** (1) aceitar que perder o keyring/arquivo de chave
torna o banco local ilegível (dados recuperáveis por sync/backup)? (2) TUI
por SSH e `bestfin sync` em cron precisam continuar sem interação? (3) mover
o banco de `~/Documents` para `$XDG_DATA_HOME/bestfin/` (exige migração de
caminho na GUI e na CLI) entra no escopo?

## Observações

- `.github/workflows/release.yml` (fallback manual) não roda o
  `build_runner`, mas os `*.g.dart` não são versionados — o build do fallback
  provavelmente falha. Não alterado aqui (fora de escopo); o `ci.yml` novo
  roda o `build_runner` antes do analyze.
- `dart run build_runner` falha fora do devShell completo na resolução do
  Flutter SDK; `flutter pub run build_runner build` funciona (já registrado em
  [[drift-patterns]]).

## Checklist

- [x] 3a. Mergers por entidade + tabela de prioridade única documentada.
- [x] 3a. `SyncService` com a mesma API pública; testes de sync passam sem mudar asserts.
- [x] 3b. `dashboard_screen.dart` quebrado em widgets por seção.
- [x] 3b. Cálculos fora do `build` (domínio/providers); testes de dashboard passam sem mudar asserts.
- [x] 4a. Bloqueio por PIN funciona sem `local_auth` (fallback PIN de 4 dígitos).
- [x] 4a. Configurações oferecem o bloqueio por PIN quando não há biometria.
- [x] 4b. Diálogo de confirmação antes de trocar a identidade de sync.
- [x] 4c. Coluna `installment_plans.updated_at` + migração v27.
- [x] 4c. Teste de migração v26 → v27.
- [x] 4c. Merge de sync usa `updated_at` (LWW) com fallback para payload antigo.
- [x] 4d. `.github/workflows/ci.yml` com analyze + test via `nix develop .#ci -c`.
- [x] 4e. Caminho do banco do `syncd` investigado e corrigido/documentado.
- [x] 4f. Proposta de banco cifrado no desktop escrita (abaixo).
- [x] 5a. `scripts/` sem `avoid_print`/`unintended_html_in_doc_comment`/`use_null_aware_elements`.
- [x] 5b. Helper de teste de migração reutilizável.
- [x] 5b. Teste da migração nova usa o helper.
- [x] `nix develop -c flutter analyze` sem aumento de issues em relação ao baseline (338/8 warnings → 329/8 warnings; nenhum issue novo).
- [x] `nix develop -c flutter test` completo (659 testes passando; o teste de desempenho de `detectSpendingAnomalies` (≤ 200 ms) oscilou para 203 ms numa rodada sob carga e passou em isolado e na rodada seguinte).

## Validação

```bash
nix develop -c dart run build_runner build --delete-conflicting-outputs
nix develop -c flutter analyze
nix develop -c flutter test
```
