{ self }:
{ config, lib, pkgs, ... }:
let
  cfg = config.services.bestfin-syncd;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.bestfin;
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
        Runtime path containing a BESTFIN:1 payload or 24-word mnemonic.
        This should normally be a /run/secrets path provided by sops-nix.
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
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      path = [ cfg.package pkgs.xvfb-run ];
      environment = {
        HOME = "/var/lib/bestfin-syncd";
        XDG_DOCUMENTS_DIR = "/var/lib/bestfin-syncd";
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
        ReadOnlyPaths = [ cfg.keyFile ];
        ReadWritePaths = [ (builtins.dirOf cfg.databasePath) ];
      };
    };
  };
}
