{
  config,
  lib,
  pkgs,
  ...
}:
let
  script = "${config.xdg.configHome}/quickshell/rise/scripts/github-inbox";

  refresh = pkgs.writeShellApplication {
    name = "dots-github-inbox";
    text = ''
      # stderr (gh/API errors) goes to journalctl --user -u dots-github-inbox
      ${pkgs.bash}/bin/bash ${lib.escapeShellArg script} >/dev/null || true
    '';
  };
in
{
  home.packages = with pkgs; [
    gh
    jq
  ];

  systemd.user.services.dots-github-inbox = {
    Unit = {
      Description = "Refresh the GitHub inbox cache read by the Quickshell bar";
      ConditionPathExists = script;
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${refresh}/bin/dots-github-inbox";
      Environment = [
        "PATH=${
          lib.concatStringsSep ":" [
            "/etc/profiles/per-user/${config.home.username}/bin"
            "${config.home.homeDirectory}/.nix-profile/bin"
            "${config.home.homeDirectory}/.local/bin"
            "/run/wrappers/bin"
            "/run/current-system/sw/bin"
          ]
        }"
      ];
    };
  };

  systemd.user.timers.dots-github-inbox = {
    Unit.Description = "Refresh the GitHub inbox cache every 5 minutes";
    Timer = {
      OnStartupSec = "1min";
      OnUnitActiveSec = "5min";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
