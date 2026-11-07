---
type: Task
id: "63"
title: "Módulo NixOS do syncd com identidade via sops-nix"
status: done
priority: medium
tags: [cli, sync, syncd, sops, nix, nixos]
timestamp: 2026-11-07T00:00:00Z
---

# Tarefa 63 — Módulo NixOS do syncd com identidade via sops-nix

**Fase:** Sync & Terminal
**Prioridade:** 🟡 Média
**Pré-requisitos:** [61-syncd-sops-keyfile](61-syncd-sops-keyfile.md)
**Relacionado:** `docs/okf/features/sync.md`, `docs/okf/development/secrets-sops.md`

## Objetivo

O daemon (`cli/sync_daemon.dart`, tarefa 61) já sabia descriptografar um
key-file cifrado com SOPS, mas o módulo NixOS (`nix/modules/bestfin-syncd.nix`)
não sustentava esse setup: sem `pkgs.sops` no `PATH` do unit e sem
`SOPS_AGE_KEY_FILE`, o `sops -d` sempre falhava no serviço; e o unit não
ordenava depois do `sops-install-secrets`, podendo subir antes de
`/run/secrets` existir num reboot. Faltava também documentar o caminho
recomendado (secret já decifrado pelo sops-nix).

## Checklist

- [x] Opções `services.bestfin-syncd.sops.enable` e `sops.ageKeyFile`
      (habilitar `ageKeyFile` implica `sops.enable`)
- [x] `pkgs.sops` no `PATH` do unit só quando a descriptografia é feita pelo daemon
- [x] `SOPS_AGE_KEY_FILE` no `environment` quando `ageKeyFile` é informado
- [x] `ageKeyFile` em `ReadOnlyPaths` (o unit roda com `ProtectHome`/`ProtectSystem=strict`)
- [x] `after = [ "sops-install-secrets.service" ]` (inofensivo se a unit não existir)
- [x] Unit roda com Mesa `llvmpipe` (`LD_LIBRARY_PATH`, `__EGL_VENDOR_LIBRARY_DIRS`,
      `LIBGL_ALWAYS_SOFTWARE=1`, `GALLIUM_DRIVER=llvmpipe`): Xvfb dá o display, mas
      não EGL/DRI — sem isso o embedder GTK aborta com
      `No provider of eglGetPlatformDisplayEXT found` em host headless (o `n100` não tem
      `/run/opengl-driver`)
- [x] Descrição de `keyFile` cobre os dois modos (sops-nix vs. arquivo cifrado lido direto)
- [x] README atualizado para o módulo (`nixosModules.bestfin-syncd`) com o secret `nostr/dl-bestfin`
- [x] `docs/okf/features/sync.md` atualizado
- [x] Validado: eval do módulo nos dois modos (`sops` no PATH e `SOPS_AGE_KEY_FILE` só no modo 2)
      e `flutter test test/cli/syncd_keyfile_test.dart` (6/6, incluindo o round-trip `sops -e`/`sops -d`)

## Notas

- O valor do secret é o payload `BESTFIN:1:<64 hex>` (ou o mnemônico BIP39) da
  **identidade existente do household** — `bestfin keygen` gera uma identidade
  nova, cuja pubkey o `writePolicy` do relay (strfry) recusa.
- Exportar o payload: `bestfin tui` › Sincronização › QR de pareamento.
- A chave age usada no modo 2 não pode ficar em `/home` (o unit roda com
  `ProtectHome = true`); usar um `sops.secrets` sob `/run/secrets`.
- `packages.bestfin` do flake embute o `syncd`; o pacote que o host NixOS
  consome por release do GitHub precisa ser ≥ v1.0.14 (a v1.0.11 não tem o
  subcomando).
