---
type: Task
id: "90"
title: "Pareamento pela CLI — bestfin pair e syncd accept"
status: in_progress
priority: medium
tags: [cli, sync, syncd, qr, pareamento]
timestamp: 2026-12-10T00:00:00Z
---

# Tarefa 90 — Pareamento pela CLI: `bestfin pair` e `syncd accept`

**Pré-requisitos:** [61-syncd-sops-keyfile](61-syncd-sops-keyfile.md),
[63-syncd-modulo-sops](63-syncd-modulo-sops.md),
[64-nsec-identity-root](64-nsec-identity-root.md),
[80-sync-qr-pairing-compat](80-sync-qr-pairing-compat.md)

## Objetivo
A identidade nasce no syncd (`bestfin keygen > <key-file>`) ou na TUI
(Sincronização → Identidade). Para adicionar outro dispositivo, uma CLI gera
o QR/código a partir da identidade **já em uso na máquina**:

- `bestfin pair [--code] [--from syncd|app] [--key-file <p>]` — QR (e, com
  `--code`, o texto) do `pairingPayload` (`nsec1…` ou `BESTFIN:1:<hex>` legado).
  Identidade, nesta ordem: `--key-file`/`BESTFIN_SYNC_KEYFILE` → syncd desta
  máquina (`lookupSyncdIdentity`: unit systemd + secret padrão do sops-nix)
  → app Linux/TUI (armazenamento seguro).
- `bestfin syncd accept --key-file <p> [--force] [--from-app] [<chave>]` —
  grava no key-file (0600, atômico, YAML `identity: …` pronto para `sops -e`)
  a chave de um dispositivo com dados, lida do stdin sem eco; ou a do app com
  `--from-app`. Recusa trocar uma identidade diferente sem `--force`.

## Checklist
- [x] `lib/cli/syncd_keys.dart` (accept, pair, escrita do key-file)
- [x] `cli_main.dart` (`pair`, `syncd accept`, ajuda) e `main.dart` (`pair` na lista de comandos CLI)
- [x] Testes `test/cli/syncd_keys_test.dart`
- [x] Analyze sem erros e suíte completa passando (749 testes)
- [ ] Verificação manual: `bestfin pair` com o syncd rodando, QR escaneado no Android sincroniza
