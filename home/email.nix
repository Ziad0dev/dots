{
  config,
  lib,
  pkgs,
  dotsLink,
  ...
}:

let
  cfg = config.dots.email;
  localMailDir = "${config.xdg.configHome}/dots-local/mail";

  dotsMail = pkgs.writeShellApplication {
    name = "dots-mail";
    runtimeInputs = with pkgs; [
      aerc
      coreutils
      gnugrep
      isync
      libnotify
      msmtp
      notmuch
      pass
      systemd
      util-linux
    ];
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-mail "$@"'';
  };
in
{
  options.dots.email = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install local-first terminal email stack (aerc, isync, msmtp, notmuch, protonmail-bridge) with configs kept outside the public repo.";
    };

    syncInterval = lib.mkOption {
      type = lib.types.strMatching "[^[:space:]].*";
      default = "5min";
      description = "Systemd timer interval for background IMAP sync via dots-mail-sync.timer.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      aerc
      isync
      msmtp
      notmuch
      protonmail-bridge
      w3m
      dotsMail
    ];

    # Generic aerc config + vim binds live in the repo; theme follows themectl;
    # personal account credentials/addresses stay in ~/.config/dots-local/mail/.
    xdg.configFile = {
      "aerc/aerc.conf".source = dotsLink "aerc/aerc.conf";
      "aerc/binds.conf".source = dotsLink "aerc/binds.conf";
      "aerc/stylesets/dots".source =
        config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/aerc";
      "aerc/accounts.conf".source =
        config.lib.file.mkOutOfStoreSymlink "${localMailDir}/aerc-accounts.conf";
      "isyncrc".source = config.lib.file.mkOutOfStoreSymlink "${localMailDir}/mbsyncrc";
      "msmtp/config".source = config.lib.file.mkOutOfStoreSymlink "${localMailDir}/msmtprc";
      "notmuch/default/config".source =
        config.lib.file.mkOutOfStoreSymlink "${localMailDir}/notmuch-config";
    };

    # Headless Proton Mail Bridge (loopback 127.0.0.1:1143 / 1025 only).
    # Guarded by ConditionPathExists so it never crash-loops before first login.
    systemd.user.services.protonmail-bridge = {
      Unit = {
        Description = "Proton Mail Bridge (loopback IMAP/SMTP)";
        After = [ "network-online.target" ];
        ConditionPathExists = "%h/.config/protonmail/bridge-v3";
        StartLimitIntervalSec = 180;
        StartLimitBurst = 5;
      };
      Service = {
        ExecStart = "${pkgs.protonmail-bridge}/bin/protonmail-bridge --noninteractive";
        Restart = "on-failure";
        RestartSec = 10;
        Nice = 10;
        MemoryHigh = "512M";
        NoNewPrivileges = true;
        PrivateTmp = true;
        LockPersonality = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Background IMAP -> ~/Maildir sync + notmuch indexing at idle priority.
    systemd.user.services.dots-mail-sync = {
      Unit = {
        Description = "Sync local Maildir (mbsync) and index with notmuch";
        After = [
          "network-online.target"
          "protonmail-bridge.service"
        ];
        ConditionPathExists = "%h/.config/dots-local/mail/mbsyncrc";
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${dotsMail}/bin/dots-mail sync";
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };

    systemd.user.timers.dots-mail-sync = {
      Unit.Description = "Periodic local Maildir sync";
      Timer = {
        OnBootSec = "2min";
        OnUnitActiveSec = cfg.syncInterval;
        Persistent = true;
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
