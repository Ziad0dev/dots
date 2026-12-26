{
  config,
  lib,
  pkgs,
  username,
  ...
}:

# Canarytokens / OpenCanary-style tripwires for the OS and LAN:
# 1. Kernel audit rules (`security.audit`) watch decoy credential files in $HOME
#    (excluded from Restic so backups never trigger false positives) and log
#    exact PID/UID/exe/path straight to journald.
# 2. A sandboxed daemon (static system user) (`dots-canary`) tails those audit events
#    and listens on decoy LAN-only TCP ports (fake SSH/HTTP/RDP banners),
#    broadcasting alerts over /run/dots-canary/alerts (and an optional webhook).
# 3. A sandboxed user service (`dots-canary-notify`) turns those alerts into
#    urgent desktop notifications.
let
  cfg = config.dots.canary;

  daemon = pkgs.writeShellApplication {
    name = "dots-canary-daemon";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      if [ -n "''${CREDENTIALS_DIRECTORY:-}" ] && [ -r "$CREDENTIALS_DIRECTORY/webhook" ]; then
        export DOTS_CANARY_WEBHOOK_FILE="$CREDENTIALS_DIRECTORY/webhook"
      fi
      exec ${pkgs.python3}/bin/python3 -I ${../scripts/dots-canary.py} "$@"
    '';
  };

  notifier = pkgs.writeShellApplication {
    name = "dots-canary-notify";
    runtimeInputs = [ pkgs.libnotify ];
    text = ''exec ${pkgs.python3}/bin/python3 -I ${../scripts/dots-canary-notify.py} "$@"'';
  };

  persistChecker = pkgs.writeShellApplication {
    name = "dots-canary-persist";
    text = ''exec ${pkgs.python3}/bin/python3 -I ${../scripts/dots-canary-persist.py} "$@"'';
  };

  hasWebhook = cfg.webhookUrlFile ? file;
  portsCsv = lib.concatMapStringsSep "," toString cfg.lanPorts;
  allowLines = lib.concatStringsSep "\n" cfg.allowedPersistencePaths;
  firstPort = if cfg.lanPorts == [ ] then "" else toString (builtins.head cfg.lanPorts);
  firstFile = if cfg.watchFiles == [ ] then "" else builtins.head cfg.watchFiles;

  cli = pkgs.writeShellApplication {
    name = "dots-canary";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      netcat-openbsd
      nix
      systemd
      util-linux
    ];
    text = ''
      export DOTS_CANARY_PERSIST_ALLOW=${lib.escapeShellArg allowLines}
      case "''${1:-status}" in
        status)
          printf 'Service:  %s (notify: %s)\n' \
            "$(systemctl is-active dots-canary 2>/dev/null || true)" \
            "$(systemctl --user is-active dots-canary-notify 2>/dev/null || true)"
          printf 'LAN ports (%s): %s\n' ${lib.escapeShellArg config.dots.lanInterface} ${lib.escapeShellArg portsCsv}
          printf 'Decoy files:\n'
          ${lib.concatMapStringsSep "\n" (f: ''printf '  %s\n' ${lib.escapeShellArg f}'') cfg.watchFiles}
          printf '\n'
          ${persistChecker}/bin/dots-canary-persist || true
          printf '\nRecent alerts:\n'
          journalctl -u dots-canary -n 50 --no-pager 2>/dev/null | grep 'CANARY \[' | tail -n 15 || echo '  (none yet)'
          ;;
        audit)
          exec ${persistChecker}/bin/dots-canary-persist "''${@:2}"
          ;;
        verify-store)
          echo "Verifying /nix/store contents against the Nix DB at idle priority..."
          exec nice -n 19 ionice -c 3 nix-store --verify --check-contents
          ;;
        test)
          ${lib.optionalString (firstFile != "") ''
            if [ -r ${lib.escapeShellArg firstFile} ]; then
              head -c 1 -- ${lib.escapeShellArg firstFile} >/dev/null || true
              printf 'Triggered OS file canary: %s\n' ${lib.escapeShellArg firstFile}
            fi
          ''}
          ${lib.optionalString (firstPort != "") ''
            printf 'canary-test\r\n' | nc -w 2 127.0.0.1 ${lib.escapeShellArg firstPort} >/dev/null 2>&1 || true
            echo "Triggered LAN port canary: 127.0.0.1:${firstPort}"
          ''}
          ;;
        *)
          echo "usage: dots-canary [status|audit|verify-store|test]" >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  options.dots.canary = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable OS file-access tripwires (kernel audit) and LAN-only decoy honeypot ports.";
    };

    lanPorts = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [
        2222
        8888
        3389
      ];
      description = "Unprivileged TCP ports opened on dots.lanInterface only as honeypot decoys.";
    };

    watchFiles = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = [
        "/home/${username}/.ssh/id_rsa_prod"
        "/home/${username}/.config/dots-canary/aws-prod.env"
        "/home/${username}/.config/dots-canary/passwords.kdbx"
      ];
      description = "Decoy file paths watched by kernel audit (-p rwa -k dots_canary) and excluded from Restic backups.";
    };

    watchPersistence = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Watch user and system persistence paths (systemd units, autostart, fish conf.d, shell rc, linger, /nix/store ro mount) for non-/nix/store entries.";
    };

    allowedPersistencePaths = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = [ ];
      description = "Declarative allowlist of non-/nix/store persistence paths that should not trigger alerts. Machine-local entries can also be placed in ~/.config/dots-local/canary-persist-allow.";
    };

    webhookUrlFile = lib.mkOption {
      type = lib.types.attrTag {
        disabled = lib.mkOption {
          type = lib.types.submodule { };
          description = "Disable external webhook push alerts (LAN/loopback-only egress).";
        };
        file = lib.mkOption {
          type = lib.types.strMatching "/.*";
          description = "Absolute path to a runtime file containing an ntfy or Discord webhook URL.";
        };
      };
      default = {
        disabled = { };
      };
      example = {
        file = "/run/secrets/canary-webhook";
      };
      description = "Optional runtime file containing an ntfy or Discord webhook URL for phone push alerts.";
    };
  };

  config = lib.mkIf cfg.enable {
    # A static system user rather than DynamicUser: the alert socket's group
    # must exist statically for the desktop user to join it, and systemd
    # refuses a dynamic user whose name matches an existing static group
    # (217/USER "User or group with specified name already exists").
    users.groups.dots-canary = { };
    users.users.dots-canary = {
      isSystemUser = true;
      group = "dots-canary";
    };
    users.users.${username}.extraGroups = [ "dots-canary" ];

    # Kernel audit rules emit straight to journald (_TRANSPORT=audit) with no
    # extra auditd daemon needed.
    security.audit.enable = true;
    security.audit.rules =
      map (p: "-w ${p} -p rwa -k dots_canary") cfg.watchFiles
      ++ lib.optionals cfg.watchPersistence [
        "-w /home/${username}/.config/systemd/user -p wa -k dots_canary_persist"
        "-w /home/${username}/.local/share/systemd/user -p wa -k dots_canary_persist"
        "-w /home/${username}/.config/autostart -p wa -k dots_canary_persist"
        "-w /home/${username}/.config/fish/conf.d -p wa -k dots_canary_persist"
        "-w /etc/systemd -p wa -k dots_canary_persist"
        "-w /var/lib/systemd/linger -p wa -k dots_canary_persist"
      ];

    # Never let Restic trip the OS file decoys during daily backups.
    services.restic.backups.home.exclude = cfg.watchFiles;

    # Seed realistic, collision-free decoy files once (mode 0600, never overwritten),
    # and ensure watched persistence directories exist so auditctl -w never fails.
    systemd.tmpfiles.rules = [
      "d /home/${username}/.ssh 0700 ${username} users -"
      "d /home/${username}/.config/dots-canary 0700 ${username} users -"
      "f /home/${username}/.ssh/id_rsa_prod 0600 ${username} users - # canary decoy SSH key — do not use\\n"
      "f /home/${username}/.config/dots-canary/aws-prod.env 0600 ${username} users - # canary decoy — do not use\\nAWS_PROFILE=prod-canary\\n"
      "f /home/${username}/.config/dots-canary/passwords.kdbx 0600 ${username} users - canary-decoy-vault\\n"
    ]
    ++ lib.optionals cfg.watchPersistence [
      "d /home/${username}/.config/systemd 0755 ${username} users -"
      "d /home/${username}/.config/systemd/user 0755 ${username} users -"
      "d /home/${username}/.local/share/systemd 0755 ${username} users -"
      "d /home/${username}/.local/share/systemd/user 0755 ${username} users -"
      "d /home/${username}/.config/autostart 0755 ${username} users -"
      "d /home/${username}/.config/fish 0700 ${username} users -"
      "d /home/${username}/.config/fish/conf.d 0700 ${username} users -"
    ];

    # Open decoy ports on the LAN interface only, never globally.
    networking.firewall.interfaces.${config.dots.lanInterface}.allowedTCPPorts = cfg.lanPorts;

    systemd.services.dots-canary = {
      description = "OS and LAN canary tripwire daemon";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      environment = {
        DOTS_CANARY_PORTS = portsCsv;
        DOTS_CANARY_PERSIST_ALLOW = allowLines;
      }
      // lib.optionalAttrs cfg.watchPersistence {
        DOTS_CANARY_PERSIST_BIN = "${persistChecker}/bin/dots-canary-persist";
      };
      serviceConfig =
        import ../lib/hardening.nix
        // {
          ExecStart = "${daemon}/bin/dots-canary-daemon";
          User = "dots-canary";
          Group = "dots-canary";
          # What DynamicUser implied: it writes only its RuntimeDirectory.
          ProtectSystem = "strict";
          RemoveIPC = true;
          # Read-only access to kernel audit records in systemd-journald.
          SupplementaryGroups = [ "systemd-journal" ];
          RuntimeDirectory = "dots-canary";
          RuntimeDirectoryMode = "0750";
          UMask = "0117";
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
          ];
          # Without a webhook, block all internet egress (LAN + loopback only).
          IPAddressDeny = if hasWebhook then "" else "any";
          IPAddressAllow =
            if hasWebhook then
              [ "any" ]
            else
              [
                "localhost"
                "link-local"
                "10.0.0.0/8"
                "172.16.0.0/12"
                "192.168.0.0/16"
              ];
          MemoryDenyWriteExecute = true;
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
            "~@resources"
          ];
          Restart = "on-failure";
          RestartSec = 5;
        }
        // lib.optionalAttrs hasWebhook {
          LoadCredential = "webhook:${cfg.webhookUrlFile.file}";
        };
      startLimitIntervalSec = 120;
      startLimitBurst = 5;
    };

    systemd.user.services.dots-canary-notify = {
      description = "Desktop alert notifier for dots-canary";
      partOf = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      environment = {
        DOTS_CANARY_PERSIST_ALLOW = allowLines;
      }
      // lib.optionalAttrs cfg.watchPersistence {
        DOTS_CANARY_PERSIST_BIN = "${persistChecker}/bin/dots-canary-persist";
      };
      serviceConfig = {
        ExecStart = "${notifier}/bin/dots-canary-notify";
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
        LockPersonality = true;
        RestrictNamespaces = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };
      startLimitIntervalSec = 120;
      startLimitBurst = 5;
    };

    environment.systemPackages = [ cli ];
  };
}
