---
type: Task
id: "63"
title: "Módulo NixOS do syncd com identidade via sops-nix"
status: done
priority: medium
tags: [cli, sync, syncd, sops, nix, nixos]
timestamp: 2026-11-07T21:28:32Z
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
- [x] `after = [ "network-online.target" "sops-install-secrets.service" ]`
      incondicional (ordering contra unit inexistente é inofensivo — vale também
      para o modo manual `keyFile = sops.secrets…path` no boot)
- [x] Unit roda com Mesa `llvmpipe` (`LD_LIBRARY_PATH`, `__EGL_VENDOR_LIBRARY_DIRS`,
      `LIBGL_ALWAYS_SOFTWARE=1`, `GALLIUM_DRIVER=llvmpipe`): Xvfb dá o display, mas
      não EGL/DRI — sem isso o embedder GTK aborta com
      `No provider of eglGetPlatformDisplayEXT found` em host headless (o `n100` não tem
      `/run/opengl-driver`)
- [x] Descrição de `keyFile` cobre os dois modos (sops-nix vs. arquivo cifrado lido direto)
- [x] Opção `sopsSecret` (default `nostr/dl-bestfin-syncd`, `null` desliga) e
      `keyFile` como `nullOr path` com default `null`: sem `keyFile` o caminho
      efetivo é o `path` do secret declarado pelo módulo (default
      `/run/secrets/<sopsSecret>`) e o secret é declarado com
      `owner`/`group` do serviço, `mode = "0400"` e
      `restartUnits = lib.mkAfter [ "bestfin-syncd.service" ]` (lista do
      operador preservada)
- [x] Integração condicional ao sops-nix importado: sem ele nada de `sops.secrets`,
      sem `requires` para unit inexistente e `keyFile` volta a ser obrigatório
      (erro de eval explícito se faltar)
- [x] "Esperar" o sops-nix: `requires` (só quando a chave vem dele) +
      `unitConfig.AssertPathExists = [ keyFilePath ]`
- [x] README atualizado para o módulo (`nixosModules.bestfin-syncd`) com o secret `nostr/dl-bestfin-syncd` e um exemplo mínimo sem `keyFile`
- [x] `docs/okf/features/sync.md` atualizado
- [x] Validado: eval do módulo nos dois modos (`sops` no PATH e `SOPS_AGE_KEY_FILE` só no modo 2)
      e `flutter test test/cli/syncd_keyfile_test.dart` (6/6, incluindo o round-trip `sops -e`/`sops -d`)
- [x] Validado offline (eval com **stub** do sops-nix, não com o sops-nix real):
      `options.sops.secrets` ausente (modo manual com `keyFile` → sem `sops` no
      PATH e `requires` vazio) e presente (defaults → secret
      `nostr/dl-bestfin-syncd` com owner/group/mode/restartUnits, `ExecStart`
      apontando para `path` do secret, `requires`/`after`), mais o cenário
      `sopsSecret = null`; `nix eval .#nixosModules.bestfin-syncd` só confirma
      que o módulo é avaliável (é uma lambda), sem host real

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
- Follow-up (2026-11-07): o módulo passou a **esperar e usar** o secret do
  sops-nix sozinho. Default `sopsSecret = "nostr/dl-bestfin-syncd"` (endereço no
  `secrets.yaml`); o operador não declara `sops.secrets` nem passa `keyFile`.
  O eval que sonda o sops-nix usa `options ? sops.secrets` — `config.sops ?
  secrets` estoura `attribute 'sops' missing` sem o módulo importado, e um `?`
  em `config` para decidir nomes de atributo recursa infinito. Como `mkIf`
  valida o caminho da opção mesmo com a condição falsa, `sops` é declarado via
  attrset condicional (`lib.optionalAttrs`). Validado com stub local: sem
  sops-nix nenhum `sops.secrets` é emitido e `keyFile` é obrigatório; com stub
  de `options.sops.secrets`, o secret `nostr/dl-bestfin-syncd` sai com
  owner/group/mode/restartUnits, `ExecStart` aponta para o `path` do secret, e
  `requires`/`after`/`AssertPathExists` estão presentes.
- Achados do review independente (2026-11-07, corrigidos na mesma branch):
  - **`AssertPathExists` estava em `serviceConfig`**, que vira `[Service]`.
    `Assert*`/`Condition*` são directives de `[Unit]`: o systemd logava
    `Unknown key 'AssertPathExists' in section [Service], ignoring` e subia o
    serviço — o fail-fast não existia. Agora vai em
    `unitConfig.AssertPathExists`; `systemd-analyze verify` no unit gerado
    (eval E2E do NixOS com stub do sops-nix) não acusa directive ignorada, e o
    controle com a directive em `[Service]` reproduz o aviso.
  - O `after = sops-install-secrets.service` havia ficado condicional a
    `sopsManagedKey`, regredindo o modo manual documentado
    (`keyFile = sops.secrets…path`): no boot o daemon podia subir antes de
    `/run/secrets` ser recriado. Voltou a ser incondicional; só o `requires`
    segue gateado.
  - O caminho da chave é derivado de `sops.secrets.<nome>.path` em vez do
    literal `/run/secrets/<nome>` (respeita `sops.defaultSymlinkPath`), e
    `restartUnits` usa `lib.mkAfter` para não descartar uma lista declarada
    pelo operador.
