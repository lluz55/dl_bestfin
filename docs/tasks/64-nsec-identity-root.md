---
type: Task
id: "64"
title: "Identidade raiz em nsec (NIP-19)"
status: done
priority: high
tags: [sync, nostr, nip19, bech32, cli, keygen, seguranca]
timestamp: 2026-11-07T20:30:00Z
---

# Tarefa 64 — Identidade raiz em `nsec` (NIP-19)

**Fase:** Sync & Terminal
**Prioridade:** 🔴 Alta
**Pré-requisitos:** [24-flutter-sync-client-e2e](24-flutter-sync-client-e2e.md),
[61-syncd-sops-keyfile](61-syncd-sops-keyfile.md)
**Relacionado:** `docs/okf/features/sync.md`, `docs/tasks/80-sync-qr-pairing-compat.md`

## Objetivo

Passar a usar `nsec1…` (NIP-19) como **raiz** das identidades de sincronização
criadas a partir desta versão. A privkey que assina os eventos Nostr passa a ser
exatamente os 32 bytes do nsec; a masterKey que cifra os payloads (AES-256-GCM)
e deriva as `d`-tags (HMAC) passa a ser HKDF-SHA256 dos mesmos bytes
(`salt="bestfin-master-v1"`, `info="master"`).

Identidades legadas (mnemônico BIP39 de 24 palavras / `BESTFIN:1:<hex>`) ficam
**intactas**: mesma privkey HKDF (`salt="bestfin-nostr-v1"`), mesma masterKey,
mesma pubkey autorizada no relay — households antigas não precisam migrar.

## Checklist

- [x] `Nip19` (`lib/features/sync/domain/nip19.dart`): `nsec1…`/`npub1…` em
      bech32 BIP-173 usando o codec do `dart_nostr` (sem dependência nova),
      com validação de HRP, 32 bytes e checksum; erros nunca carregam material da chave
- [x] `E2ECryptoService.deriveMasterKeyFromNsec` (HKDF-SHA256, salt
      `bestfin-master-v1`, info `master`) + helpers hex
- [x] `parseIdentity(raw)` / `generateNsecIdentity()` / `isIdentityToken(raw)`
      (`data/services/sync_identity_parser.dart`) resolvendo nsec, payload
      legado e mnemônico no mesmo `SyncKeyMaterial`
      (`kind`, `backupSecret`, `masterKey`, `nostrPrivkeyHex`, `pubkeyHex`, `npub`)
- [x] `NostrSyncService`: identidade nsec persiste o **nsec** cifrado com a
      mesma KEK da masterKey (um mnemônico não reconstrói a privkey nesse
      modelo); legado continua derivando tudo da masterKey; `signOut` limpa os
      novos campos; carga inconsistente (nsec ausente/não corresponde) é purgada
- [x] `SyncIdentity` ganhou `kind`/`npub`; `createIdentity`/`importIdentity`
      passam a criar/importar nsec e devolvem `backupSecret`; `useIdentity`
      ativa material já resolvido sem tocar no secure storage
- [x] `bestfin keygen`: stdout = **uma linha** `nsec1…` (redirecionável para
      `sync.nsec`); stderr = `npub`, pubkey hex e aviso de backup único
- [x] `bestfin syncd`: key-file aceita `nsec1…`, `BESTFIN:1:<hex>`, mnemônico,
      YAML/JSON `identity: …` e arquivo cifrado com SOPS; nsec com checksum
      inválido → exit 1 com mensagem sem material
- [x] GUI/TUI: criar identidade mostra o nsec (não mais 24 palavras), login/
      recuperação/scanner aceitam nsec ou mnemônico, QR de pareamento usa
      `nsec1…` para identidades novas e mantém `BESTFIN:1:<hex>` nas legadas
- [x] Wire format Nostr inalterado (kind 30078, tags `d`/`t`, ciphertext AES-GCM)
- [x] Vetores de regressão capturados **antes** do refactor (mnemônico,
      `BESTFIN:1:` → privkey/pubkey/masterKey/recovery verifier/`d`-tag) e
      travados em `test/features/sync/e2e_crypto_legacy_vectors_test.dart`
- [x] Testes: `nip19_test.dart`, `sync_identity_parser_test.dart`,
      `e2e_crypto_legacy_vectors_test.dart`, `nostr_identity_persistence_test.dart`
      (round-trip nsec/legado no secure storage mockado), `keygen_test.dart`,
      `syncd_keyfile_test.dart`; `flutter analyze` sem erros e `flutter test`
      com a suíte de sync/CLI verde

## Decisões

- **bech32 sem dependência nova:** o codec vem do `dart_nostr` (já usado pelo
  transporte); `Nip19` só adiciona validações. O ambiente Nix é offline para
  novos pacotes.
- **`backupSecret` explícito:** a GUI/TUI exibem o backup real da raiz
  (`nsec` ou mnemônico). O nome `mnemonic` no retorno de `createIdentity` foi
  trocado por `backupSecret` porque um nsec não é mnemônico.
- **Persistência:** `nostr_identity_kind` (`nsec`/`legacy`) +
  `nostr_encrypted_identity_backup` (nsec cifrado pela KEK). Instalações sem
  esse campo são tratadas como legadas — zero migração de dados.
- **QR:** `nsec1…` tem 63 chars (modo byte, ~versão 4) e é lido pelo scanner;
  o payload legado `BESTFIN:1:<hex>` (modo alfanumérico, ~versão 5) continua
  sendo gerado para identidades legadas, preservando QRs já usados.

## Notas

- `bestfin keygen` **só** gera identidade nova: para um household que já tem
  pubkey autorizada no relay (ex.: `writePolicy` do strfry), use a chave
  existente (`bestfin tui` › Sincronização › QR / `identity: nsec1…`).
- nsec é a chave privada: nunca logar, nunca commitar. O daemon mantém o
  conteúdo descriptografado apenas em memória.
- Testes de `test/features/backup/*` falham no working tree por mudanças em
  andamento de outra tarefa (validação de arquivo SQLite) — não relacionado a
  esta tarefa.
