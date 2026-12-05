{ self }:
{ config, options, lib, pkgs, ... }:
let
  cfg = config.services.bestfin-syncd;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.bestfin;
  # `sops` só entra no PATH quando o daemon precisa descriptografar o
  # key-file ele mesmo. Com o secret já decifrado pelo sops-nix em
  # /run/secrets, o payload chega em texto plano e o binário é dispensável.
  sopsEnabled = cfg.sops.enable || cfg.sops.ageKeyFile != null;

  # O módulo do sops-nix declara `options.sops.secrets` quando importado no
  # host. Sondar `options` (e não `config`) é o que mantém o eval são para quem
  # não usa sops-nix: `config.sops ? secrets` falha com "attribute 'sops'
  # missing" e um `?` em `config` dentro do `config` recursaria infinito.
  sopsNixAvailable = options ? sops.secrets;

  # A identidade vem do sops-nix: `keyFile` omitido, `sopsSecret` ligado e o
  # sops-nix importado (sem ele não existe quem materialize o secret, e
  # `keyFile` continua obrigatório). Nesse cenário o secret é declarado pelo
  # módulo e o unit passa a `requires` o `sops-install-secrets` — `requires` de
  # unit inexistente faria o start falhar. O `after` (ordering) é sempre
  # aplicado, porque ordering contra unit inexistente é inofensivo.
  sopsManagedKey = cfg.keyFile == null && cfg.sopsSecret != null && sopsNixAvailable;

  # Caminho efetivo da identidade. A opção `keyFile` é `nullOr path` (aceita
  # caminho literal); quando o caminho é derivado do sops-nix ele é uma string
  # de runtime, não um path. Derivar de `sops.secrets.<nome>.path` (e não do
  # literal `/run/secrets/<nome>`) respeita `sops.defaultSymlinkPath`. Não
  # recursa: o conjunto de nomes em `sops.secrets` depende só de
  # `sopsManagedKey`, nunca de `keyFilePath`.
  keyFilePath =
    if cfg.keyFile != null then
      cfg.keyFile
    else if sopsManagedKey then
      config.sops.secrets.${cfg.sopsSecret}.path
    else
      throw ''
        services.bestfin-syncd: nenhuma identidade configurada — defina
        `keyFile` (o default `sopsSecret` só vira caminho quando o sops-nix está
        importado no host).'';

  # Diretório do banco. O StateDirectory só cria /var/lib/bestfin-syncd; um
  # `databasePath` fora dele precisa do diretório criado (tmpfiles) antes do
  # start — senão o `ReadWritePaths` aponta para um caminho inexistente e o
  # systemd aborta a unit com 226/NAMESPACE, sem log do daemon.
  stateDir = "/var/lib/bestfin-syncd";
  databaseDir = builtins.dirOf cfg.databasePath;
  customDatabaseDir = databaseDir != stateDir;

  command = lib.escapeShellArgs (
    [ "${cfg.package}/bin/bestfin" "syncd" "--db" cfg.databasePath "--key-file" keyFilePath ]
    ++ cfg.extraArgs
  );
in
{
  options.services.bestfin-syncd = {
    enable = lib.mkEnableOption "BestFin continuous Nostr synchronization daemon";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "inputs.bestfin.packages.${pkgs.system}.bestfin";
      description = "BestFin package containing the bestfin executable.";
    };

    sopsSecret = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "nostr/dl-bestfin-syncd";
      description = ''
        Nome do secret do sops-nix que guarda a identidade do household:
        `nsec1…` (NIP-19), o payload `BESTFIN:1:<hex>` ou o mnemônico BIP39 de
        24 palavras. Com `keyFile = null` (default) e o sops-nix importado no
        host, o módulo lê o `path` do secret (por default
        `/run/secrets/<sopsSecret>`) e declara
        `sops.secrets.<sopsSecret>` com `owner`/`group` do serviço e
        `mode = "0400"` — o operador só precisa criar a entrada em
        `secrets.yaml`. Enquanto a entrada não existir, o
        `sops-install-secrets.service` falha na **ativação** (o
        `nixos-rebuild switch` aborta), não só no journal do daemon.

        `null` desliga a integração: aí `keyFile` volta a ser obrigatório.
      '';
    };

    keyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Runtime path containing the identity root: a `nsec1…` (NIP-19), a
        `BESTFIN:1:<hex>` payload or a 24-word BIP39 mnemonic. Generate a fresh
        one with `bestfin keygen` (stdout = one `nsec1…` line; stderr = npub,
        pubkey and the single-backup warning), or export the root of an
        existing identity from `bestfin tui` › Sincronização › QR de
        pareamento.

        **`null` (default) — identidade via sops-nix:** o caminho efetivo é o
        `path` do secret declarado pelo módulo (por default
        `/run/secrets/<sopsSecret>`, ver `sopsSecret`). O sops-nix decifra no
        boot, então o daemon lê texto plano e não precisa do `sops` no unit.

        **Informado — modo manual**, com precedência sobre `sopsSecret`. Dois
        setups são suportados:

        - **secret do sops-nix já decifrado:** aponte para o `.path` de um
          `sops.secrets` (`/run/secrets/...`) que você mesmo declara.
        - **arquivo cifrado lido direto:** aponte para um YAML/JSON cifrado com
          SOPS e habilite `sops` (abaixo); o daemon roda `sops -d` e mantém o
          texto plano só em memória.

        Deve ser um caminho de runtime (`/run/secrets/...`), nunca um
        caminho literal do Nix store.
      '';
    };

    databasePath = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/bestfin-syncd/bestfin.sqlite";
      description = ''
        SQLite database used by the daemon. Must be an absolute path outside
        `/home` and `/root` (the unit runs with `ProtectHome = true`). When it
        is not under `/var/lib/bestfin-syncd`, its directory is created with
        tmpfiles, owned by the service user.

        Do not point it at the GUI database of an interactive user: the daemon
        runs as its own user and two processes writing the same SQLite file
        (WAL) is unsupported. To share the identity with the desktop app, use
        `sops.shareWithUsers` + `bestfin --use-syncd` instead — each side keeps
        its own database and they converge through the relays.
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "bestfin-syncd";
      description = "System user that runs the daemon.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "bestfin-syncd";
      description = "System group that runs the daemon.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional arguments passed to bestfin syncd.";
    };

    sops = {
      enable = lib.mkEnableOption ''
        reading `keyFile` as a SOPS-encrypted document (adds `sops` to the
        unit PATH — the daemon runs `sops -d` itself)'';

      shareWithUsers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "lluz" ];
        description = ''
          Usuários interativos que podem LER o secret para usar a mesma
          identidade do daemon (`bestfin tui --use-syncd`). Liga `mode =
          "0440"` no secret (grupo do serviço).

          O módulo **não** mexe em `users.users` (definir usuários a partir de
          uma condição que lê `config` no `mkMerge` gera recursão infinita):
          adicione cada usuário ao grupo do serviço no host, ex.
          `users.users.lluz.extraGroups = [ "bestfin-syncd" ];`.

          Atenção: quem lê o secret controla a identidade — assina eventos no
          relay e decifra todo o histórico sincronizado.
        '';
      };

      ageKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = ''
          Path to the age private key used by `sops`, exported to the unit as
          `SOPS_AGE_KEY_FILE`. Setting this implies `sops.enable`. The unit
          runs with `ProtectHome = true`, so the key cannot live under
          `/home` — use a sops-nix secret under `/run/secrets` (or another
          path readable by the service user).
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      assertions = [
        {
          assertion = lib.hasPrefix "/" cfg.databasePath;
          message = "services.bestfin-syncd.databasePath precisa ser um caminho absoluto (recebido: ${cfg.databasePath}).";
        }
        {
          assertion =
            !(lib.hasPrefix "/home/" cfg.databasePath || lib.hasPrefix "/root/" cfg.databasePath);
          message = ''
            services.bestfin-syncd.databasePath (${cfg.databasePath}) fica em
            /home ou /root, que a unit não enxerga (ProtectHome = true). Use um
            caminho como /var/lib/bestfin-syncd/bestfin.sqlite; para usar a
            mesma identidade no app gráfico, veja sops.shareWithUsers.'';
        }
      ];

      systemd.tmpfiles.rules = lib.optional customDatabaseDir
        "d ${databaseDir} 0700 ${cfg.user} ${cfg.group} - -";

      users.users.${cfg.user} = lib.mkIf (cfg.user == "bestfin-syncd") {
        isSystemUser = true;
        group = cfg.group;
        home = stateDir;
      };
      users.groups.${cfg.group} = lib.mkIf (cfg.group == "bestfin-syncd") { };

      systemd.services.bestfin-syncd = {
        description = "BestFin sync daemon (Nostr, serverless E2E)";
        wantedBy = [ "multi-user.target" ];
        # O secret do sops-nix pode ser materializado por uma unit
        # (`sops-install-secrets.service`) **ou no initrd** (é o caso do n100:
        # `initrd-nixos-activation-start: sops-install-secrets: Imported …`).
        # Por isso nada de `requires`: exigir uma unit que não existe faz o
        # start falhar (a unit fica `inactive (dead)` sem log). O `after` segue
        # inofensivo quando a unit não existe, e `AssertPathExists` (abaixo)
        # falha explícito se o secret não estiver no lugar.
        after = [ "network-online.target" "sops-install-secrets.service" ];
        wants = [ "network-online.target" ];

        path = [ cfg.package pkgs.xvfb-run ] ++ lib.optional sopsEnabled pkgs.sops;
        environment = {
          HOME = "/var/lib/bestfin-syncd";
          XDG_DOCUMENTS_DIR = "/var/lib/bestfin-syncd";
          # O embedder GTK exige um contexto EGL; Xvfb provê o display, mas não
          # EGL/DRI. Sem Mesa (llvmpipe) o daemon aborta em host headless com
          # "No provider of eglGetPlatformDisplayEXT found" — vale para o
          # syncd mesmo sem janela, porque o Dart só roda depois do FlView.
          LD_LIBRARY_PATH = "${pkgs.mesa}/lib:${pkgs.libglvnd}/lib";
          __EGL_VENDOR_LIBRARY_DIRS = "${pkgs.mesa}/share/glvnd/egl_vendor.d";
          LIBGL_ALWAYS_SOFTWARE = "1";
          GALLIUM_DRIVER = "llvmpipe";
        } // lib.optionalAttrs (cfg.sops.ageKeyFile != null) {
          SOPS_AGE_KEY_FILE = toString cfg.sops.ageKeyFile;
        };

        serviceConfig = {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          StateDirectory = "bestfin-syncd";
          StateDirectoryMode = "0700";
          ExecStartPre = "${pkgs.coreutils}/bin/touch ${lib.escapeShellArg cfg.databasePath}";
          # Flutter's Linux embedder initializes GTK before Dart dispatches the
          # CLI command. Xvfb supplies the private display required by GTK while
          # keeping syncd fully headless.
          ExecStart = "${pkgs.xvfb-run}/bin/xvfb-run -a ${command}";
          Restart = "on-failure";
          RestartSec = "5s";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          ReadOnlyPaths = [ keyFilePath ]
            ++ lib.optional (cfg.sops.ageKeyFile != null) cfg.sops.ageKeyFile;
          ReadWritePaths = [ databaseDir ];
        };

        # `Assert*`/`Condition*` são directives de `[Unit]`, não de `[Service]`
        # — em `serviceConfig` o systemd loga "Unknown key name ... ignoring" e
        # sobe o serviço (o fail-fast não existe). Sem o secret materializado
        # (decifragem falhou, boot interrompido) o start falha explícito no
        # journal em vez de rodar sem identidade.
        unitConfig = lib.optionalAttrs sopsManagedKey {
          AssertPathExists = [ keyFilePath ];
        };
      };
    }

    # `sops.secrets` só existe quando o sops-nix está importado. A presença
    # deste attrset de topo precisa ser decidida só por `options` — se
    # dependesse de um valor de `config` (ex.: `cfg.keyFile`), o merge do módulo
    # recursaria ao coletar os nomes dos atributos. Por isso o nível interno é
    # que fica condicionado a `sopsManagedKey`; `mkIf` não serve aqui porque ele
    # valida o caminho da opção mesmo com a condição falsa ("The option `sops'
    # does not exist"). `mkDefault` deixa uma declaração explícita do operador
    # ter precedência.
    (lib.optionalAttrs sopsNixAvailable {
      sops.secrets = lib.optionalAttrs sopsManagedKey {
        ${cfg.sopsSecret} = {
          owner = lib.mkDefault cfg.user;
          group = lib.mkDefault cfg.group;
          # Compartilhado com usuários interativos (`sops.shareWithUsers`), o
          # secret precisa de leitura de grupo; sozinho fica só do dono.
          mode = lib.mkDefault (
            if cfg.sops.shareWithUsers == [ ] then "0400" else "0440"
          );
          # `mkAfter` (não `mkDefault`): uma lista declarada pelo operador é
          # preservada e o serviço é apenas acrescentado a ela.
          restartUnits = lib.mkAfter [ "bestfin-syncd.service" ];
        };
      };
    })
  ]);
}
