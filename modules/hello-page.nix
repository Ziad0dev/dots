{
  lib,
  pkgs,
  username,
  ...
}:

let
  source = ../pkgs/hello-page;
  dir = "/home/${username}/the-page";
  user = username;
  port = 8137;

  hardening = import ../lib/hardening.nix // {
    # The state directory lives under /home/<user>/the-page; ProtectHome=true
    # replaces /home/<user> with a root-owned mount point that blocks traversal
    # by the non-root service user, so keep /home read-only and open only dir.
    ProtectHome = "read-only";
    ProtectSystem = "strict";
    PrivateIPC = true;
    UMask = "0077";
    # SQLite creates journal/WAL sidecars next to data.db. The service uses
    # this directory only for state; executable code and assets are in the store.
    ReadWritePaths = [ dir ];
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
      "~@resources"
    ];
  };

  serveScript = pkgs.writeShellApplication {
    name = "hello-page-serve";
    runtimeInputs = with pkgs; [
      tailscale
      jq
      coreutils
    ];
    text = ''
      for _ in $(seq 1 30); do
        # `status --json` exits 0 even while the backend is still NoState/Starting,
        # and `serve` refuses to run until it's Running, so wait for that
        state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true)
        case "$state" in
          Running)
            exec tailscale serve --bg --https 443 http://127.0.0.1:${toString port}
            ;;
          Stopped | NeedsLogin | NeedsMachineAuth)
            echo "tailscale is $state; skipping serve"
            exit 0
            ;;
        esac
        sleep 2
      done
      echo "tailscaled never became ready" >&2
      exit 1
    '';
  };
in
{
  services.tailscale = {
    enable = lib.mkDefault true;
    useRoutingFeatures = lib.mkDefault "client";
  };
  # the tailnet only gets the page (443, tailscale serve) and Jellyfin
  # (media.nix); nothing else on this host is reachable from it
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 443 ];

  systemd.services.hello-page = {
    description = "the page";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig = {
      ConditionPathExists = "${dir}/data.db";
      StartLimitIntervalSec = 60;
      StartLimitBurst = 5;
    };

    environment = {
      PORT = toString port;
      HOST = "127.0.0.1";
      DB_PATH = "${dir}/data.db";
      CONFIG_PATH = "${dir}/config.json";
      CONTENT_DIR = "${dir}/content";
    };

    serviceConfig = hardening // {
      ExecStart = "${pkgs.python3}/bin/python3 -I ${source}/app.py";
      WorkingDirectory = "${source}";
      User = user;
      Group = "users";
      Restart = "always";
      RestartSec = 5;
      EnvironmentFile = "-/var/lib/secrets/the-page.env";
    };
  };

  systemd.services.hello-page-serve = {
    description = "publish the page to the tailnet";
    wantedBy = [ "multi-user.target" ];
    after = [
      "tailscaled.service"
      "hello-page.service"
    ];
    wants = [ "tailscaled.service" ];
    restartIfChanged = false;
    unitConfig.ConditionPathExists = "${dir}/data.db";
    serviceConfig = import ../lib/hardening.nix // {
      # Run asynchronously so waiting on tailscaled does not block multi-user.target at boot.
      Type = "exec";
      RuntimeMaxSec = "90s";
      ProtectSystem = "strict";
      PrivateIPC = true;
      RestrictAddressFamilies = [ "AF_UNIX" ];
      IPAddressDeny = "any";
      ExecStart = lib.getExe serveScript;
    };
  };

  # daily sqlite snapshot of the notes into ${dir}/backups (keeps the last 14)
  systemd.timers.hello-page-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
    };
  };
  systemd.services.hello-page-backup = {
    description = "snapshot the page's notes";
    unitConfig.ConditionPathExists = "${dir}/data.db";
    environment = {
      DB_PATH = "${dir}/data.db";
      BACKUP_DIR = "${dir}/backups";
    };
    path = with pkgs; [
      dots-cli
      python3
      sqlite
      coreutils
      findutils
    ];
    serviceConfig = hardening // {
      Type = "oneshot";
      User = user;
      Group = "users";
      RestrictAddressFamilies = [ "AF_UNIX" ];
      IPAddressDeny = "any";
      ExecStart = "${pkgs.bash}/bin/bash ${source}/tools/backup.sh";
    };
  };

}
