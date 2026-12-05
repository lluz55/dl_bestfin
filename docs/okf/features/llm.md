---
type: Feature
title: LLM (opcional, só CLI/TUI) e System One
description: O app não embarca mais LLM; restam a ponte opcional da CLI/TUI para um llama-server local e as decisões tipadas do System One. A inteligência do app é determinística (on-device-intelligence).
tags: [llm, ia, llama.cpp, cli, tui, system-one]
timestamp: 2026-12-05T00:00:00Z
---

## Estado atual

O LLM **não faz parte do app** (GUI Android/Linux). `lib/features/llm/`
(chat, auto-categorização, insights e narrativas por LLM, download de modelo,
FFI `llama_cpp_dart`) e `lib/features/ai/` foram removidos em `c3796c3`,
junto com as bibliotecas nativas do llama.cpp no APK e a UI de
onboarding/configurações correspondente.

Tudo o que o app sugere hoje é calculado em Dart puro, sem modelo de
linguagem: ver [[on-device-intelligence]] (categoria por palavras,
favorecidos parecidos, recorrências, duplicatas, anomalias, insights por
template) e [[categorization-rules]] (regras do usuário).

## O que ainda usa LLM

| Uso | Arquivo | Comportamento |
|---|---|---|
| Refinamento do `bestfin add "frase"` | `lib/cli/llm_bridge.dart` | consulta um `llama-server` já rodando em `127.0.0.1:8087`; timeout curto, nunca baixa/carrega modelo; em falha, segue a heurística |
| Chat na TUI | `lib/cli/tui/screens/chat_screen.dart` | conversa e insights do mês via o mesmo `llama-server`; sem servidor, avisa e cai no resumo determinístico |
| Servidor local (dev) | `flake.nix` (script do devShell) | sobe o `llama-server` na porta 8087 com o modelo indicado |

Nenhum desses caminhos envia dados para fora da máquina: o servidor é local.

## System One / Jev (Task 62)

Decisões tipadas (não geração de texto). O contrato `SystemOneClient`
(`lib/core/intelligence/domain/system_one.dart`) abstrai perguntas `choice`,
`score` e `noul`; `HttpSystemOneClient` consome `POST /v1/systemone`.

- **GUI:** endpoint/modelo em Configurações, switch para ativar/desativar sem
  apagar a credencial; a chave fica em `flutter_secure_storage`.
- **CLI:** configuração pelo ambiente do processo; `BESTFIN_SYSTEM_ONE_ENABLED=0`
  desliga. URL e modelo customizados permitem Laya, Von ou outro backend
  compatível.
- No `bestfin add`, System One só refina tipo e categoria com confiança
  mínima de 0,65 (`system_one_transaction_refiner.dart`). Valor, contas,
  confirmação, partida dobrada e persistência seguem determinísticos. Falha
  remota nunca bloqueia o lançamento.

## Dependências

- [Transações](transactions.md) — o `add` da CLI grava pelo repositório
- [[on-device-intelligence]] — o que substitui o LLM no app
- [[categorization-rules]] — regras do usuário vencem qualquer sugestão

# Citations

[1] Commit `c3796c3` — "feat: remove AI/LLM features"
[2] [Task 55 — CLI/TUI com linguagem natural](../../tasks/index.md)
[3] [Task 62 — System One](../../tasks/index.md)
[4] [Task 83 — Inteligência on-device sem LLM](../../tasks/83-inteligencia-on-device-sem-llm.md)
