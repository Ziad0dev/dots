{
  config,
  pkgs,
  ...
}:
let
  nightlight = pkgs.writeShellApplication {
    name = "dots-nightlight";
    runtimeInputs = [
      pkgs.systemd
      pkgs.libnotify
    ];
    text = ''
      unit="dots-gammastep.service"
      case "''${1:-toggle}" in
        status) systemctl --user is-active --quiet "$unit" && echo on || echo off ;;
        on)     systemctl --user start "$unit" ;;
        off)    systemctl --user stop "$unit" ;;
        *)      if systemctl --user is-active --quiet "$unit"; then
                  systemctl --user stop "$unit"
                else
                  systemctl --user start "$unit"
                fi ;;
      esac
    '';
  };

  hdr = pkgs.writeShellApplication {
    name = "dots-hdr";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.lua
    ];
    text = ''
      mkdir -p -- "''${XDG_STATE_HOME:-$HOME/.local/state}/dots/indicators"
      exec ${pkgs.lua}/bin/lua ${../../scripts/dots-hdr.lua} "$@"
    '';
  };

  vpn = pkgs.writeShellApplication {
    name = "dots-vpn";
    runtimeInputs = [
      pkgs.gnugrep
      pkgs.mullvad
    ];
    text = ''
      case "''${1:-toggle}" in
        status) mullvad status | grep -qi "^Connected" && echo on || echo off ;;
        on)  mullvad connect ;;
        off) mullvad disconnect ;;
        *)   if mullvad status | grep -qi "^Connected"; then mullvad disconnect; else mullvad connect; fi ;;
      esac
    '';
  };

  thumbPrune = pkgs.writeShellApplication {
    name = "dots-thumb-prune";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
    ];
    text = ''
      D="$HOME/.cache/quickshell-img-thumbs"
      M="$HOME/.cache/quickshell-media-thumbs"
      H="$HOME/.cache/quickshell-img-thumb-hashes.tsv"
      [ -d "$D" ] && find "$D" -type f -name '*-512.jpg' -atime +30 -delete || true
      [ -d "$M" ] && find "$M" -type f -atime +30 -delete || true
      if [ -f "$H" ]; then
        awk -F '\t' '{ i = index($0, "\t"); k = substr($0, 1, i-1); if (!(k in seen)) o[++n] = k; seen[k] = substr($0, i+1) } END { for (j = 1; j <= n; j++) print o[j] "\t" seen[o[j]] }' "$H" > "$H.t" && mv -f "$H.t" "$H"
      fi
      rm -f "$HOME/.cache/quickshell-theme-picker"/*.tmp 2>/dev/null || true
    '';
  };
in
{
  home.packages = [
    nightlight
    hdr
    vpn
  ];

  systemd.user.services.dots-thumb-prune = {
    Unit.Description = "Prune quickshell picker thumbnail caches";
    Service = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      ExecStart = "${thumbPrune}/bin/dots-thumb-prune";
    };
  };

  systemd.user.timers.dots-thumb-prune = {
    Unit.Description = "Weekly quickshell thumbnail cache prune";
    Timer = {
      OnCalendar = "weekly";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  xdg.configFile."swayosd/style.css".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/swayosd.css";

  systemd.user.services.swayosd = {
    Unit = {
      Description = "swayosd-server";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
      StartLimitIntervalSec = 180;
      StartLimitBurst = 5;
    };
    Service = {
      Environment = [ "GSK_RENDERER=ngl" ];
      ExecStart = "${pkgs.swayosd}/bin/swayosd-server";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

  systemd.user.services.dots-gammastep = {
    Unit = {
      Description = "gammastep night light";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
      StartLimitIntervalSec = 180;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p %S/dots/indicators";
      ExecStart = "${pkgs.gammastep}/bin/gammastep -c %h/.config/gammastep/config -t 2700:2700";
      ExecStartPost = "${pkgs.coreutils}/bin/touch %S/dots/indicators/nightlight";
      ExecStopPost = "-${pkgs.coreutils}/bin/rm -f %S/dots/indicators/nightlight";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
