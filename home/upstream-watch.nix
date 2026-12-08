{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dots.upstreamWatch;

  watchDir = pkgs.runCommandLocal "dots-upstream-watches" { } (
    lib.concatStringsSep "\n" (
      [ ''mkdir -p "$out"'' ]
      ++ lib.mapAttrsToList (
        name: w:
        let
          q = lib.escapeShellArg name;
        in
        ''
          mkdir -p "$out"/${q}
          cp ${pkgs.writeText "upstream-watch-${name}-description" w.description} "$out"/${q}/description
          cp ${pkgs.writeText "upstream-watch-${name}-url" w.url} "$out"/${q}/url
          cp ${pkgs.writeShellScript "upstream-watch-${name}-check" w.check} "$out"/${q}/check
          chmod +x "$out"/${q}/check
        ''
      ) cfg.watches
    )
  );

  engine = pkgs.writeShellApplication {
    name = "dots-upstream-watch";
    bashOptions = [
      "nounset"
      "pipefail"
    ];
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gawk
      git
      gnugrep
      jq
      libnotify
    ];
    text = ''
      export DOTS_UPSTREAM_WATCHES="${watchDir}"
      exec ${pkgs.dots-cli}/bin/dots-cli dots-upstream-watch "$@"
    '';
  };
in
{
  options.dots.upstreamWatch = {
    enable = lib.mkEnableOption "upstream fix watcher read by the Quickshell bar";

    interval = lib.mkOption {
      type = lib.types.strMatching "[^[:space:]].*";
      default = "daily";
      description = "systemd OnCalendar expression for the watch timer.";
    };

    watches = lib.mkOption {
      default = { };
      description = ''
        Upstream conditions to poll. Each check runs with the helpers
        raw <owner/repo> <ref> <path>, remote_ref <url> <ref> and
        moved <key> <value> in scope. Exit 0 when the fix has landed,
        1 while still waiting, anything else on error. Anything the
        check prints becomes the detail line in the bar tooltip.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            description = lib.mkOption {
              type = lib.types.str;
              default = "";
            };
            url = lib.mkOption {
              type = lib.types.strMatching "https?://.*";
            };
            check = lib.mkOption { type = lib.types.lines; };
          };
        }
      );
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ engine ];

    systemd.user.services.dots-upstream-watch = {
      Unit.Description = "Check whether watched upstream fixes have landed";
      Service = {
        Type = "oneshot";
        ExecStart = "${engine}/bin/dots-upstream-watch notify";
      };
    };

    systemd.user.timers.dots-upstream-watch = {
      Unit.Description = "Poll watched upstream repositories";
      Timer = {
        OnCalendar = cfg.interval;
        Persistent = true;
        RandomizedDelaySec = "30m";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
