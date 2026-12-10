---
type: Feature
title: Sincronização (Household)
description: Sync E2E serverless entre dispositivos via relays Nostr (NIP-78), sem backend próprio.
tags: [sync, nostr, e2e, criptografia, household, serverless]
timestamp: 2026-07-04T00:00:00Z
---

## Responsabilidade

Sincroniza dados financeiros entre dispositivos do mesmo usuário (ou household compartilhado) publicando eventos cifrados em relays [Nostr](https://github.com/nostr-protocol/nips) públicos. Não existe backend próprio — os relays são infraestrutura de terceiros redundante por design e nunca veem dados em texto claro, apenas blobs AES-256-GCM opacos.

> Substituiu o backend Go + AES-256-GCM sobre HTTP descrito nas tarefas 23/24
> (ver `docs/tasks/24-flutter-sync-client-e2e.md`). Este documento descreve a
> arquitetura atual.

## Arquitetura E2E

```
Cliente Flutter (identidade)
  nsec1… (NIP-19, 32 bytes secp256k1) ──► privkey que assina os eventos Nostr
  nsec ──HKDF-SHA256("bestfin-master-v1", info="master")──► masterKey (32 bytes)
  masterKey ──AES-256-GCM──► payloads e `d`-tags das entidades
  masterKey ──PBKDF2-SHA256(600k iters)──► KEK ──► masterKey + nsec cifrados
                                                    em secure storage

Identidade legada (households antigas, comportamento inalterado)
  mnemônico BIP39 (24 palavras) ──► masterKey (entropia do mnemônico)
  masterKey ──HKDF-SHA256("bestfin-nostr-v1", info="nostr")──► privkey Nostr

Push
  registro (Drift) → JSON → AES-256-GCM(masterKey) → NostrEvent kind:30078
    tags: [d, entityId] [t, entityType] [deleted, "true"]?
  → publicado em paralelo em todos os relays configurados (defaultRelays)

Pull
  query kind:30078 authors:[nossa pubkey] since:cursor, paginada com `until`
  → filtra eventos de outros pubkeys (defesa contra relay que ignora `authors`)
  → AES-256-GCM.decrypt(masterKey) → JSON → upsert no Drift (last-write-wins por updated_at)
```

A identidade **é** a chave: qualquer dispositivo que importe a mesma raiz deriva
o mesmo par de chaves Nostr e a mesma masterKey, e portanto lê/escreve os mesmos
eventos. Não há conceito de "conta" nem "servidor de autenticação" — pareamento
é só compartilhar a raiz (tela ou QR code).

Duas raízes coexistem, sem migração forçada:

| Raiz | Criada por | Privkey Nostr | MasterKey | Backup |
|---|---|---|---|---|
| `nsec1…` (NIP-19) | `bestfin keygen`, "nova identidade" na GUI/TUI | os próprios 32 bytes do nsec | HKDF(salt `bestfin-master-v1`) | o nsec |
| mnemônico BIP39 (24 palavras) / `BESTFIN:1:<hex>` | versões anteriores | HKDF(masterKey, salt `bestfin-nostr-v1`) | entropia do mnemônico | o mnemônico |

Identidades legadas continuam com a **mesma pubkey** autorizada no relay — nada
muda para households antigas; só as identidades novas usam o nsec como raiz.

## Sem Backend

Não existe servidor próprio. `backend/` (Go + SQLite) foi removido — a sincronização depende apenas de relays Nostr públicos (`wss://`), sem custo de infraestrutura, sem NixOS module, sem Cloudflare Tunnel.

## Cliente Flutter

| Arquivo | Propósito |
|---|---|
| `data/services/e2e_crypto_service.dart` | Deriva masterKey ↔ mnemônico (BIP39) e masterKey ↔ nsec (HKDF), KEK (PBKDF2), privkey Nostr legada (HKDF), cifra/decifra payloads (AES-256-GCM) |
| `data/services/sync_identity_parser.dart` | `parseIdentity`/`generateNsecIdentity`: resolve `nsec1…`, `BESTFIN:1:<hex>` e mnemônico no mesmo `SyncKeyMaterial` (raiz + privkey + pubkey + masterKey) |
| `domain/nip19.dart` | `nsec1…`/`npub1…` (bech32 BIP-173 via `dart_nostr`), com validação de HRP, tamanho e checksum |
| `data/services/nostr_sync_service.dart` | Implementa `SyncTransport` sobre `dart_nostr`: push/pull de eventos kind:30078, live subscription, backoff por relay, presença de dispositivo; persiste a raiz no secure storage (nsec cifrado pela KEK quando a identidade é nsec) |
| `data/services/sync_transport.dart` | Interface `SyncTransport` — abstrai o transporte (hoje só há a implementação Nostr) |
| `data/services/sync_service.dart` | Orquestra sync: lê `sync_queue`, serializa, chama `SyncTransport.pushRecords`/`pullRecords`, aplica upserts no Drift |
| `data/repositories/household_repository.dart` | Household/membros — armazenamento local (Drift), sem chamada de rede |
| `presentation/screens/login_screen.dart` | Importa identidade existente a partir do `nsec1…` ou do mnemônico |
| `presentation/screens/register_screen.dart` | Gera nova identidade (nsec novo) |
| `presentation/screens/mnemonic_display_screen.dart` / `mnemonic_recovery_screen.dart` | Exibe a chave de recuperação gerada (nsec ou mnemônico legado) / recupera identidade a partir dela — "recovery" no modelo Nostr é reimportar a raiz, pois ela **é** a identidade |
| `presentation/screens/identity_qr_screen.dart` / `qr_scanner_screen.dart` | Pareamento de outro dispositivo via QR code da raiz (nsec ou payload legado) |
| `presentation/screens/household_screen.dart` | Gestão do household |
| `presentation/screens/sync_settings_screen.dart` | Status de conexão + gestão de relays (`relay_status_section.dart` / `relay_manager_section.dart`) |
| `presentation/widgets/relay_manager_section.dart` | UI para adicionar/remover relays e restaurar os padrões (usa `relayListProvider`) |
| `presentation/providers/sync_provider.dart` | `SyncStateNotifier` (auto-sync); `relayListProvider`/`RelayListNotifier` (lista de relays configurável) |
| `cli/tui/sync_engine.dart` | `TuiSyncEngine` — o mesmo auto-sync da GUI dentro da TUI, sem Riverpod: live subscription + push com debounce de 3s + poll de 1min; `bestfin sync` one-shot reusa o pipeline (ver [[tui]]) |
| `cli/sync_daemon.dart` | `bestfin syncd` — daemon headless (systemd/NixOS) rodando o mesmo `TuiSyncEngine`; identidade via `--key-file`/`BESTFIN_SYNC_KEYFILE` (`nsec1…`, `BESTFIN:1:<hex>` ou mnemônico) em texto plano **ou cifrado com SOPS** (o daemon roda `sops -d`, chave age via `SOPS_AGE_KEY_FILE`/`SOPS_AGE_KEY`), conteúdo descriptografado só em memória; `extractIdentityContent` procura o `nsec1…` em qualquer ponto do arquivo, então a saída do `keygen` (3 linhas) vale inteira como key-file |
| `cli/syncd_keys.dart` | `bestfin pair` (QR + `--code` do `pairingPayload`; identidade do `--key-file`/env → syncd desta máquina via `lookupSyncdIdentity` → app Linux/TUI) e `bestfin syncd accept` (grava no key-file, 0600 e atômico, a chave de um dispositivo com dados lida do stdin, ou a do app com `--from-app`; `--force` para trocar). Ver [[tasks/90-pair-cli-syncd-accept]] |
| `cli/cli_main.dart` | `bestfin keygen` — gera um keypair `nsec1…`/`npub1…` novo (stdout = `nsec:`, `npub:` e `pubkey:` hex, uma por linha; stderr = só o aviso de backup único); `nix run .#keygen` roda o mesmo binário |

Módulo NixOS (`nix/modules/bestfin-syncd.nix`): `services.bestfin-syncd` lê a
identidade do sops-nix por default — `sopsSecret = "nostr/dl-bestfin-syncd"`
(caminho efetivo = `path` do secret, default
`/run/secrets/nostr/dl-bestfin-syncd`), secret declarado pelo próprio módulo
(owner/group do serviço, `mode = 0400`, `restartUnits`), unit com
`After=sops-install-secrets.service` sempre e `Requires=`/`AssertPathExists=`
(no `[Unit]`, não no `[Service]`) quando a chave vem de lá; sem o arquivo o
serviço nem tenta subir, e sem a entrada no `secrets.yaml` é a **ativação** do
sops-nix que falha (o `nixos-rebuild switch` aborta). O nome antigo do secret
era `nostr/dl-bestfin`. `keyFile` explícito tem precedência e permite duas
coisas: um `sops.secrets…path` que o operador declara, ou, com
`sops.enable = true` + `sops.ageKeyFile`, um documento cifrado que o próprio
daemon descriptografa (o unit passa a ter `pkgs.sops` no PATH e
`SOPS_AGE_KEY_FILE`; a chave age deve ficar fora de `/home`, porque o serviço
roda com `ProtectHome`). Sem o sops-nix importado, `keyFile` volta a ser
obrigatório.


## Pareamento por QR

O QR **não** contém um documento: é a própria raiz, em texto.

```
nsec1…                                  (identidade nova — 63 chars)
BESTFIN:1:<64 chars hex MAIÚSCULO>      (identidade legada)
```

`SyncKeyMaterial.pairingPayload` escolhe o formato; `E2ECryptoService.masterKeyToQrPayload`
gera o payload legado e `qrPayloadToMnemonic` continua decodificando apenas o
formato legado (payload ou 24 palavras). Scanner/importador usam
`isIdentityToken`/`parseIdentity`, que aceitam nsec, payload e mnemônico (com
validação de checksum bech32/BIP39) — QRs antigos continuam funcionando. Ver
[[tasks/80-sync-qr-pairing-compat]].

## Troca de identidade

Criar, importar (nsec/24 palavras) ou escanear um QR **com uma identidade já
ativa** passa por `confirmIdentityChange`
(`presentation/widgets/confirm_identity_change_dialog.dart`): o diálogo avisa
que o aparelho deixa de sincronizar com a identidade atual, que os dados locais
serão enviados para a nova (backfill por pubkey) e que sem o backup da chave
atual não há volta. Sem identidade (primeiro pareamento) não pergunta nada. A
TUI pede a mesma confirmação ao criar e ao importar.

## Merge no pull

Cada tipo de entidade tem um merger em `data/mergers/` (`RemoteMerger`); a
ordem de aplicação é a tabela `kSyncMergeOrder` em `sync_merge_order.dart`,
que documenta o motivo de cada nível (FKs). Tipo novo sincronizado = merger
novo + entrada nessa tabela.

## Modelo de Dados (Nostr)

- **Kind 30078** (NIP-78, "application-specific data", replaceable por `d`-tag).
- Tags: `['d', entityId]` (chave de replace), `['t', entityType]` (ex.: `transaction`, `account`, `device_presence`), `['deleted', 'true']` opcional para tombstones.
- Schema v26 (tasks 86/87): novo `entityType` `categorization_rule` (regras de categorização; merge last-write-wins, ignorado se a categoria não existe no aparelho) e campo `external_id` no payload de `transaction` (ausente em payloads antigos → valor local preservado). Ambos são aditivos: versões antigas ignoram o tipo desconhecido e o campo extra.
- `content`: payload JSON do registro, cifrado com AES-256-GCM usando a masterKey (nunca a chave privada Nostr).
- `defaultRelays` (`nostr_sync_service.dart`): lista padrão de ~10 relays públicos verificados (sem paywall de escrita). Redundância: a sync segue funcionando enquanto ao menos 1 relay responder.
- **Relays configuráveis pelo usuário:** a lista pode ser personalizada (adicionar/remover) na tela de sync. É persistida por dispositivo em `SharedPreferences` (`nostr_custom_relays`), independente da identidade (sobrevive ao sign-out). `NostrSyncService.updateRelays`/`resetRelaysToDefaults` persistem e reconectam; `normalizeRelayUrl` valida/normaliza (prefixa `wss://`, tira barra final). Remover o último relay não é permitido; lista vazia cai para os padrões.

## Resiliência

- **Backoff por relay**: falha/erro/NOTICE de rate-limit coloca o relay em cooldown exponencial (30s→16min, com jitter); relay em cooldown é excluído da lista ativa até expirar.
- **Log local de eventos não confirmados** (`nostrEventLogDao`): todo evento é persistido localmente *antes* de publicar; `replayUnpublished()` reenvia o que não foi confirmado por nenhum relay.
- **Paginação no pull**: relays limitam resultados por query (~500), então o pull pagina com `until` decrescente até uma página vazia.
- **Live subscription**: assinatura Nostr mantida aberta (não fecha no EOSE) para reagir a mudanças remotas em segundos, com o poll periódico como rede de segurança.

## Notificações de Atualização do App (Developer Broadcast)

Além do sync de dados do usuário, o app assina um segundo canal Nostr controlado exclusivamente pelo desenvolvedor para receber notificações de nova versão.

```
Developer keypair (privkey no CI, pubkey embutida em kDeveloperNostrPubkey)
  → evento kind:30078  d-tag:'app_update'
     content: { version, changelog?, download_url?, published_at, is_critical }
     conteúdo em JSON plain-text — SEM cifração (anúncio público)

Cada instância do app:
  startUpdateListener() → assinatura live authors:[kDeveloperNostrPubkey]
  → _isNewerVersion(info.version, kAppVersion)
  → emite em appUpdateEvents → appUpdateProvider
  → banner _UpdateBanner no main.dart (persistente, dismissível, no topo)
```

| Item | Detalhe |
|---|---|
| Pubkey dev | `df0e05800998ec8159e052491107294b2f85d6594ea9d45ebc9765c98a2d8c70` |
| Privkey dev | Secret `BESTFIN_DEV_NOSTR_PRIVKEY` no CI (nunca no repositório) |
| Script de publicação | `scripts/publish_update.dart` |
| Modelo | `domain/models/app_update_info.dart` |
| Provider | `appUpdateProvider` em `sync_provider.dart` |

O canal de atualização é independente da identidade do usuário — funciona mesmo sem sync ativo, desde que haja pelo menos um relay acessível.

## Dependências

- [Segurança](security.md) — masterKey cifrada em `flutter_secure_storage`
- Todas as features de dados — qualquer entidade pode ser sincronizada

# Citations

[1] [Task 24 — Flutter Sync Client E2E (histórico + nota de migração)](../../tasks/24-flutter-sync-client-e2e.md)
[2] [NIP-78 — Application-specific data](https://github.com/nostr-protocol/nips/blob/master/78.md)
