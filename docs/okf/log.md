# BestFin OKF — Update Log

## 2026-12-05
* **Update** (task 82): `features/pdf-import.md` reescrito — fluxo com OCR (imagem e PDF escaneado), extrator de comprovante, motores (ML Kit/tesseract), corpus e captura (`debug ocr-dump`), manifesto mesclado conferido no build debug; seção de fallback LLM removida.
* **Update** (task 83): `features/llm.md` reescrito — o LLM saiu do app em `c3796c3`; restam a ponte opcional da CLI/TUI (`llama-server` :8087) e o System One. `features/on-device-intelligence.md` — limiares e tempos medidos.
* **Update** (tasks 85–87): regras de categorização no backup JSON, na revisão de PDF/OCR e na TUI; extrato OFX/CSV por compartilhamento no Android, edição por linha na revisão e tela na TUI; busca visível no Início e na barra lateral.
* **Update** (task 88): `features/security.md` — bloqueio só com PIN e `appLockEnabledProvider`; `features/sync.md` — troca de identidade com confirmação e mergers por entidade (`kSyncMergeOrder`); `architecture/drift-patterns.md` — schema v27 e procedimento de teste de migração (`MigrationTestDb`); `features/installments.md` — LWW por `updatedAt`; `features/tui.md` — banco do `syncd`; `development/environment.md` — CI.

## 2026-11-29
* **Creation**: Conceitos `features/search.md` (task 85), `features/categorization-rules.md` (task 86) e `features/bank-import.md` (task 87).
* **Update**: `architecture/drift-patterns.md` — schema v26 (`categorization_rules`, `transactions.externalId`); `features/sync.md` — entidade `categorization_rule` e campo `external_id`.

## 2026-11-11
* **Creation**: Conceito `features/on-device-intelligence.md` (task 83).
* **Update**: `features/llm.md` aponta para a inteligência sem LLM; OCR de comprovantes no Linux via tesseract (task 82, fase 3).

## 2026-07-11
* **Creation**: Conceito `development/okf-workflow.md` — protocolo OKF para agentes e integração com opencode (skill e comando `/okf` globais em `~/.config/opencode/`, `opencode.json` no repo, Seção 0 do AGENTS.md).
* **Creation**: Criado `docs/tasks/index.md` — índice de tarefas com status e progresso (Passo 3 do protocolo), gerado a partir das 47 tasks existentes.

## 2026-06-29
* **Initialization**: Criado bundle OKF inicial cobrindo arquitetura, domínio, features e desenvolvimento.
* **Creation**: Adicionados 18 conceitos de features, 4 de domínio, 4 de arquitetura e 3 de desenvolvimento.
