# BestFin 🏦

Um app de finanças pessoais focado em produtividade e automação, construído com Flutter e Nix.

## Tecnologias

- **Framework:** Flutter (Android, Linux, Web)
- **Environment:** Nix Flake
- **State Management:** Riverpod 3
- **Local Database:** Drift (SQLite) com SQLCipher (criptografia em repouso)
- **Design:** Material Design 3 Expressive
- **Sync:** Nostr (NIP-78) — E2E AES-256-GCM, serverless, sem backend próprio

## Sincronização entre Dispositivos

O sync é serverless: os dados são cifrados com AES-256-GCM na chave mestra do usuário antes de serem publicados em relays [Nostr](https://github.com/nostr-protocol) públicos. Nenhum relay vê dados em texto claro.

Para sincronizar em outro dispositivo, basta importar o mesmo mnemônico BIP39 de 24 palavras — não há conta nem servidor de autenticação.

## Notificações de Nova Versão

Quando uma nova versão é publicada, todos os dispositivos com o app instalado recebem uma notificação automática via Nostr. O mecanismo usa um keypair fixo do desenvolvedor (a chave pública está embutida no app); quando o relay entrega o evento, o app exibe um banner no topo da tela.

Para publicar uma notificação de atualização após um release:

```bash
BESTFIN_DEV_NOSTR_PRIVKEY=<privkey> \
  nix develop -c dart run scripts/publish_update.dart \
    --version X.Y.Z \
    --changelog "Descrição das mudanças" \
    --download-url "https://github.com/user/bestfin/releases/tag/vX.Y.Z"
```

> A chave privada do desenvolvedor deve ser mantida como secret `BESTFIN_DEV_NOSTR_PRIVKEY` no CI e nunca commitada no repositório. A chave pública correspondente já está embutida em `lib/core/constants/app_info.dart`.

## Pré-requisitos

- [Nix](https://nixos.org/download.html) com flakes habilitados.

## Setup do Ambiente

O projeto utiliza um `flake.nix` que empacota o Flutter SDK, o Android SDK e todas as dependências nativas necessárias (pkg-config, gtk3, libepoxy, etc).

Para entrar no ambiente de desenvolvimento:
```bash
nix develop
```

Todas as dependências e variáveis de ambiente (como `ANDROID_HOME`, `JAVA_HOME`, `PATH`) serão configuradas automaticamente.

### Comandos Básicos

Rode dentro do `nix develop`:

- **Baixar pacotes:** `flutter pub get`
- **Gerar código (Riverpod/Drift):** `flutter pub run build_runner build --delete-conflicting-outputs`
- **Rodar Linux:** `flutter run -d linux`
- **Rodar Android:** `flutter run -d emulator-5554` (após iniciar o emulador Android)
- **Rodar Web:** `flutter run -d chrome`

## Daemon de Sincronização (`syncd`)

Para sincronização contínua sem abrir o app, `bestfin syncd` roda o mesmo
`TuiSyncEngine` da TUI (live subscription Nostr, push com debounce e poll de
1min) em modo headless — feito para um serviço `systemd` ou um módulo NixOS.
O daemon não abre janela nem precisa de terminal.

```bash
bestfin syncd --key-file ~/.config/bestfin/sync.key    # texto plano
BESTFIN_SYNC_KEYFILE=/run/secrets/bestfin-sync.key bestfin syncd   # via env
```

O **key-file** pode estar em texto plano **ou cifrado com SOPS** (YAML/JSON
contendo `identity: nsec1…`, `BESTFIN:1:<hex>` ou um mnemônico BIP39 de 24
palavras) — o daemon detecta o formato e descriptografa in-process via `sops -d`,
usando `SOPS_AGE_KEY_FILE` / `SOPS_AGE_KEY` (mesmo mecanismo do devShell e do
sops-nix). O conteúdo descriptografado fica só em memória: nada é logado nem
gravado no secure storage do app.

Para gerar uma identidade **nova** (um household novo, não o atual):

```bash
bestfin keygen > sync.nsec   # stdout = exatamente uma linha nsec1…
                             # stderr = npub, pubkey e o aviso de backup único
```

Exit codes: `0` shutdown gracioso (SIGTERM/SIGINT), `1` erro de runtime,
`2` uso inválido (sem chave). O logging é uma linha por evento, pronta para
`journalctl -u bestfin-syncd`.

### Subindo o `syncd` como serviço NixOS (via `sops-nix`)

O `flake.nix` expõe `packages.bestfin` (mesmo binário da GUI/TUI) e o módulo
`nixosModules.bestfin-syncd`, que já cuida do usuário de sistema, do SQLite em
`/var/lib/bestfin-syncd`, do `xvfb-run` (o embedder GTK inicializa antes do
dispatch da CLI) e do hardening do unit.

Dois modos de identidade — em ambos o valor é a raiz da **mesma identidade do
household**: `nsec1…`, o payload `BESTFIN:1:<64 hex>` ou o mnemônico BIP39 de 24
palavras, que você exporta em `bestfin tui` › Sincronização › QR de pareamento
(um `keygen` gera uma identidade **nova**, com pubkey nova: ela não enxerga os
dados já publicados pelo household atual):

| Modo | `keyFile` | Precisa de `sops` no unit |
|---|---|---|
| **sops-nix (recomendado)** | `.path` de um `sops.secrets` — decifrado no boot | não (segredo chega em texto plano) |
| arquivo cifrado lido direto | YAML/JSON cifrado com `identity: nsec1…` / `BESTFIN:1:…` | sim — o daemon roda `sops -d` |

```nix
# flake.nix do seu sistema
inputs.bestfin.url = "github:<user>/dl_bestfin";
inputs.sops-nix.url = "github:Mic92/sops-nix";

# configuration.nix
{ config, inputs, ... }: {
  imports = [
    inputs.sops-nix.nixosModules.sops
    inputs.bestfin.nixosModules.bestfin-syncd
  ];

  # secrets.yaml: nostr → dl-bestfin: "nsec1…", "BESTFIN:1:<64 hex>" ou mnemônico
  sops.secrets."nostr/dl-bestfin" = {
    owner = "bestfin-syncd";
    group = "bestfin-syncd";
    mode = "0400";
    restartUnits = [ "bestfin-syncd.service" ];
  };

  services.bestfin-syncd = {
    enable = true;
    keyFile = config.sops.secrets."nostr/dl-bestfin".path;

    # Modo 2 — arquivo cifrado lido pelo próprio daemon: troque `keyFile`
    # pelo caminho do .enc.yaml e habilite:
    #   sops = { enable = true; ageKeyFile = config.sops.secrets."age-key".path; };
    # A chave age não pode morar em /home (o unit roda com ProtectHome).
  };
}
```

Depois de aplicar, a chave vive em `/run/secrets/nostr/dl-bestfin` (efêmera,
decifrada no boot pelo `sops-nix`) e o daemon sincroniza continuamente contra
os relays configurados. Logs em `journalctl -u bestfin-syncd -f`.

## Interface de Terminal (TUI)

O mesmo binário `bestfin` também roda inteiro no terminal, sem abrir janela
gráfica — útil para lançar despesas rápido, consultar relatórios por SSH ou
gerar backups em script.

```bash
bestfin tui                 # menu com todas as áreas do app (sync contínuo)
bestfin tui metas           # abre direto numa área (aceita prefixo e sem acento)
bestfin add "mercado 50 no cartão"   # lançamento por linguagem natural
bestfin sync                # sincroniza uma vez e sai (para scripts/cron)
bestfin --help              # lista as áreas e os atalhos
```

Todas as áreas da interface gráfica estão disponíveis: painel, transações
(com sugestões do histórico, lote e split), contas (com reconciliação),
categorias, cartões, orçamentos, metas, parcelamentos, recorrências,
financiamentos, investimentos, relatórios, projeção de caixa, conquistas,
chat com o LLM local, importação de PDF, backup, sincronização (com QR de
pareamento no terminal), grupos familiares e configurações. Com a TUI
aberta o sincronismo é contínuo — mudanças dos outros dispositivos chegam
em segundos e o que você grava é publicado automaticamente.

Navegação: `↑↓`/`j k` movem, `↵` abre, `1`-`9` selecionam direto, `q` volta;
os atalhos de cada tela aparecem no rodapé. As escritas passam pelos mesmos
use cases da GUI, então entram normalmente na fila de sincronização.

Opções úteis: `--db <caminho>` aponta para outro `bestfin.sqlite`;
`BESTFIN_TUI=0` força o modo não interativo em scripts.

**Sem sessão gráfica (SSH, TTY puro, systemd):** o embedder GTK do Linux exige
um contexto EGL mesmo para comandos que nunca abrem janela (`tui`, `add`,
`sync`, `syncd`, `--help`) — o Dart só roda depois que o `FlView` é criado.
Os apps do flake detectam a ausência de `DISPLAY`/`WAYLAND_DISPLAY` e reexecutam
o binário sob `xvfb-run` com Mesa em `llvmpipe` (software, sem GPU). O
stdin/stdout continuam sendo os do seu terminal, então a TUI funciona normal:

```bash
nix run .#bestfin -- tui      # headless-safe: Xvfb + llvmpipe automáticos
nix run .#tui                 # atalho equivalente
nix run .#bestfin -- add "mercado 50"   # idem para os demais subcomandos
```

Em sessão gráfica nada muda (Xvfb não é usado). O mesmo vale para o unit do
`syncd`: o módulo NixOS já exporta `LD_LIBRARY_PATH`/`__EGL_VENDOR_LIBRARY_DIRS`
do Mesa e `LIBGL_ALWAYS_SOFTWARE=1`.
