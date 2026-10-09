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
gravado no secure storage do app. O `nsec1…` é procurado em qualquer ponto do
arquivo, então a saída inteira do `keygen` (três linhas) serve como key-file.

Para gerar uma identidade **nova** (um household novo, não o atual):

```bash
bestfin keygen > sync.key   # stdout = nsec, npub e pubkey (uma por linha)
                            # stderr = aviso de backup único
nix run .#keygen > sync.key # mesma coisa pelo flake
```

O stdout é exatamente:

```
nsec: nsec1…
npub: npub1…
pubkey: <64 hex>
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

| Modo | Opção | Precisa de `sops` no unit |
|---|---|---|
| **sops-nix (default)** | nenhuma — o módulo lê e declara `nostr/dl-bestfin-syncd` | não (segredo chega em texto plano) |
| arquivo cifrado lido direto | `keyFile` = YAML/JSON cifrado com `identity: nsec1…` / `BESTFIN:1:…` | sim — o daemon roda `sops -d` |

Com o sops-nix importado não há secret nem `keyFile` para declarar: o módulo
cria `sops.secrets."nostr/dl-bestfin-syncd"` (owner/group do serviço,
`mode = 0400`, `restartUnits = [ "bestfin-syncd.service" ]`), ordena o unit
depois do `sops-install-secrets` (`After=`, incondicional) e o requer quando a
chave vem de lá (`Requires=`). A chave é lida no `path` do secret — por default
`/run/secrets/nostr/dl-bestfin-syncd` — e o `[Unit]` leva
`AssertPathExists=`: sem o arquivo o serviço nem tenta subir.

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

  services.bestfin-syncd.enable = true;   # o resto é default

  # secrets.yaml: a chave onde você cola a raiz do household
  #   nostr:
  #     dl-bestfin-syncd: "nsec1…"   # ou "BESTFIN:1:<64 hex>" / "palavra … palavra"
}
```

> **Atenção:** com `enable = true` e o `sopsSecret` default, a entrada
> `nostr: dl-bestfin-syncd:` **precisa** existir no `secrets.yaml`. Enquanto não
> existir é a **ativação** que falha — o `sops-install-secrets.service` não
> encontra o secret e o `nixos-rebuild switch` aborta —, não só o journal do
> daemon.
>
> **Migração:** o nome citado em versões anteriores era `nostr/dl-bestfin`. Para
> continuar com ele, crie a entrada homônima no `secrets.yaml` e use
> `services.bestfin-syncd.sopsSecret = "nostr/dl-bestfin";` (o valor do secret
> é o mesmo; o endereço é que muda).

Opções para os outros casos:

- `sopsSecret` (default `"nostr/dl-bestfin-syncd"`) — outro endereço no
  `secrets.yaml`; `null` desliga a integração.
- `keyFile` — caminho explícito, com precedência sobre `sopsSecret`. Dois usos:
  o `.path` de um `sops.secrets` que **você** declara, ou um YAML/JSON cifrado
  que o próprio daemon descriptografa (`sops = { enable = true; ageKeyFile =
  config.sops.secrets."age-key".path; }` — nesse modo o unit ganha `pkgs.sops`
  no `PATH` e `SOPS_AGE_KEY_FILE`, e a chave age não pode morar em `/home`
  porque o unit roda com `ProtectHome`).
- Sem o sops-nix importado (ou com `sopsSecret = null`), `keyFile` volta a ser
  **obrigatório** — o eval falha com uma mensagem explícita se você esquecer.

Depois de aplicar, a chave vive no `path` do secret (default
`/run/secrets/nostr/dl-bestfin-syncd`) — efêmera, decifrada no boot pelo
`sops-nix` — e o daemon sincroniza continuamente contra os relays configurados.
Logs em `journalctl -u bestfin-syncd -f`.

## Interface de Terminal (TUI)

O mesmo binário `bestfin` também roda inteiro no terminal, sem abrir janela
gráfica — útil para lançar despesas rápido, consultar relatórios por SSH ou
gerar backups em script.

Na raiz do projeto, use o app `tui` exposto pelo flake:

```bash
nix run .#tui                       # menu com todas as áreas (sync contínuo)
nix run .#tui -- metas              # abre direto numa área
nix run .#bestfin -- add "mercado 50 no cartão"
nix run .#bestfin -- sync           # sincroniza uma vez e sai
nix run .#bestfin -- --help          # ajuda completa da CLI
```

Para abrir a interface terminal, prefira `nix run .#tui`; não acrescente o
subcomando `tui`, pois o atalho já o fornece.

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
`--key-file <arquivo>` (ou `BESTFIN_SYNC_KEYFILE`) ativa a identidade de sync a
partir do arquivo — `nsec1…`, `BESTFIN:1:<hex>`, mnemônico ou o blob cifrado
com SOPS — **sem** gravar no secure storage; `--use-syncd` usa a identidade do
`syncd` que roda **nesta máquina** (lê o `--key-file` da unit
`bestfin-syncd.service`, ou o secret padrão do sops-nix); `BESTFIN_TUI=0` força
o modo não interativo em scripts.

Sem `--key-file` nem `--use-syncd`, a TUI tenta a identidade do `syncd`
automaticamente e só segue sem identidade se nada for encontrado.

```bash
nix run .#bestfin -- tui --use-syncd          # mesma identidade do daemon
nix run .#bestfin -- --use-syncd              # GUI idem
```

No NixOS, para o seu usuário poder ler o secret do daemon (modo `0440`):

```nix
services.bestfin-syncd.sops.shareWithUsers = [ "lluz" ];
users.users.lluz.extraGroups = [ "bestfin-syncd" ];
```

> Quem lê o secret controla a identidade: assina eventos no relay e decifra o
> histórico sincronizado. Habilite só em máquina de confiança.

> Em host sem keyring/Secret Service (ex.: COSMIC sem `gnome-keyring`) o
> `flutter_secure_storage` não funciona: importar a identidade pela TUI a deixa
> válida **só na sessão** (a tela avisa), e a forma permanente é
> `bestfin tui --use-syncd` (ou `--key-file`) ou ativar o keyring no host.

**Sem sessão gráfica (SSH, TTY puro, systemd):** o embedder GTK do Linux exige
um contexto EGL mesmo para comandos que nunca abrem janela (`tui`, `add`,
`sync`, `syncd`, `keygen`, `--help`) — o Dart só roda depois que o `FlView` é
criado.
Os apps do flake detectam a ausência de `DISPLAY`/`WAYLAND_DISPLAY` e reexecutam
o binário sob `xvfb-run` com Mesa em `llvmpipe` (software, sem GPU). O
stdin/stdout continuam sendo os do seu terminal, então a TUI funciona normal:

```bash
nix run .#bestfin -- tui      # headless-safe: Xvfb + llvmpipe automáticos
nix run .#tui                 # atalho equivalente
nix run .#bestfin -- add "mercado 50"   # idem para os demais subcomandos
nix run .#keygen              # identidade nova (nsec/npub/pubkey no stdout)
```

Em sessão gráfica nada muda (Xvfb não é usado). O mesmo vale para o unit do
`syncd`: o módulo NixOS já exporta `LD_LIBRARY_PATH`/`__EGL_VENDOR_LIBRARY_DIRS`
do Mesa e `LIBGL_ALWAYS_SOFTWARE=1`.
