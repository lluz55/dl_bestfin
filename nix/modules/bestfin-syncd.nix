{ self }:
{ config, lib, pkgs, ... }:
let
  cfg = config.services.bestfin-syncd;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.bestfin;
  # `sops` só entra no PATH quando o daemon precisa descriptografar o
  # key-file ele mesmo. Com o secret já decifrado pelo sops-nix em
  # /run/secrets, o payload chega em texto plano e o binário é dispensável.
  sopsEnabled = cfg.sops.enable || cfg.sops.ageKeyFile != null;
  command = lib.escapeShellArgs (
    [ "${cfg.package}/bin/bestfin" "syncd" "--db" cfg.databasePath "--key-file" cfg.keyFile ]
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

    keyFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        Runtime path containing the identity root: a `nsec1…` (NIP-19), a
        `BESTFIN:1:<hex>` payload or a 24-word BIP39 mnemonic. Generate a fresh
        one with `bestfin keygen` (stdout = one `nsec1…` line; stderr = npub,
        pubkey and the single-backup warning), or export the root of an
        existing identity from `bestfin tui` › Sincronização › QR de
        pareamento. Dois setups são suportados:

        - **sops-nix (recomendado):** declare o secret com
          `sops.secrets."nostr/dl-bestfin"` e aponte `keyFile` para o
          `.path` dele (`/run/secrets/nostr/dl-bestfin`). O sops-nix decifra
          no boot, então o daemon lê texto plano e não precisa do `sops`.
        - **arquivo cifrado lido direto:** aponte `keyFile` para um
          YAML/JSON cifrado com SOPS e habilite `sops` (abaixo); o daemon
          roda `sops -d` e mantém o texto plano só em memória.

        Deve ser um caminho de runtime (`/run/secrets/...`), nunca um
        caminho literal do Nix store.
      '';
    };

    databasePath = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/bestfin-syncd/bestfin.sqlite";
      description = "SQLite database used by the daemon.";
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

  config = lib.mkIf cfg.enable {
    users.users.${cfg.user} = lib.mkIf (cfg.user == "bestfin-syncd") {
      isSystemUser = true;
      group = cfg.group;
      home = "/var/lib/bestfin-syncd";
    };
    users.groups.${cfg.group} = lib.mkIf (cfg.group == "bestfin-syncd") { };

    systemd.services.bestfin-syncd = {
      description = "BestFin sync daemon (Nostr, serverless E2E)";
      wantedBy = [ "multi-user.target" ];
      # sops-install-secrets (sops-nix) recria /run/secrets no boot; se o
      # key-file vier de lá, o daemon precisa esperar por ele. Ordenar por
      # uma unit inexistente é inofensivo no systemd.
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
        ReadOnlyPaths = [ cfg.keyFile ]
          ++ lib.optional (cfg.sops.ageKeyFile != null) cfg.sops.ageKeyFile;
        ReadWritePaths = [ (builtins.dirOf cfg.databasePath) ];
      };
    };
  };
}
