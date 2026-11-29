# Kernel & Nix tracker dashboard on http://127.0.0.1:8138.
#
# Optional GitHub token for the PR/release cards (higher rate limit):
#   /var/lib/secrets/lkml-tracker.env   GITHUB_TOKEN=...
{
  pkgs,
  ...
}:

let
  source = ../pkgs/lkml-tracker;
  port = 8138; # 8080 is llama.cpp (llm.nix)

  hardening = import ../lib/hardening.nix // {
    ProtectHome = true;
    ProtectSystem = "strict";
    PrivateIPC = true;
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
      "~@resources"
    ];
  };
in
{
  systemd.services.lkml-tracker = {
    description = "Kernel & Nix tracker dashboard";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig = {
      StartLimitIntervalSec = 60;
      StartLimitBurst = 5;
    };

    environment = {
      PYTHONDONTWRITEBYTECODE = "1";
      HOME = "/var/cache/lkml-tracker";
      XDG_CACHE_HOME = "/var/cache/lkml-tracker";
    };

    serviceConfig = hardening // {
      ExecStart = "${pkgs.python3}/bin/python3 -I ${source}/tracker.py --host 127.0.0.1 --port ${toString port}";
      WorkingDirectory = "${source}";
      DynamicUser = true;
      CacheDirectory = "lkml-tracker";
      Restart = "always";
      RestartSec = 5;
      EnvironmentFile = "-/var/lib/secrets/lkml-tracker.env";
    };
  };
}
