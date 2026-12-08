{
  config,
  lib,
  pkgs,
  ...
}:
let
  paths = import ./paths.nix { inherit config lib pkgs; };

  # KillMode=process keeps apps launched from the bar alive across a restart
  # (they detach into their own sessions), so the bar's own helpers are reaped
  # here: whatever is still in its cgroup in the session of the instance that
  # just stopped.
  reapHelpers = pkgs.writeShellApplication {
    name = "dots-quickshell-reap-helpers";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
      pkgs.procps
    ];
    text = ''
      main=$(systemctl --user show -p ExecMainPID --value quickshell.service)
      cg="/sys/fs/cgroup$(systemctl --user show -p ControlGroup --value quickshell.service)"
      [ -n "$main" ] && [ "$main" != 0 ] && [ -r "$cg/cgroup.procs" ] || exit 0
      while read -r pid; do
        sid=$(ps -o sid= -p "$pid" 2>/dev/null | tr -d ' ') || continue
        if [ "$sid" = "$main" ]; then kill "$pid" 2>/dev/null || true; fi
      done < "$cg/cgroup.procs"
      exit 0
    '';
  };

  # Runs a command with transparent huge pages off for it and its children
  # (inherited across exec). With THP "always", Qt's per-thread malloc arenas
  # got backed by mostly-empty 2 MB pages: ~160 MB of quickshell's RSS.
  thpOff = pkgs.writeCBin "thp-off" ''
    #include <stdio.h>
    #include <sys/prctl.h>
    #include <unistd.h>
    int main(int argc, char **argv) {
      if (argc < 2) { fputs("usage: thp-off command [args...]\n", stderr); return 2; }
      prctl(PR_SET_THP_DISABLE, 1, 0, 0, 0);
      execvp(argv[1], argv + 1);
      perror(argv[1]);
      return 127;
    }
  '';

  # Session lock launcher: takes the single-instance lock and exports the same
  # PATH / QML_IMPORT_PATH / QT_PLUGIN_PATH as quickshell.service so the lock
  # screen can load Qt5Compat, QtMultimedia and WebP wallpapers even when
  # launched outside the bar's unit (hypridle, keybinds).
  dotsLock = pkgs.writeShellApplication {
    name = "dots-lock";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      exec 9>"''${XDG_RUNTIME_DIR:?}/dots-lock.lock"
      flock -n 9 || exit 0
      export PATH=${lib.escapeShellArg paths.servicePath}
      export QML_IMPORT_PATH=${lib.escapeShellArg paths.qmlImportPath}
      export QT_PLUGIN_PATH=${lib.escapeShellArg paths.qtPluginPath}
      exec ${config.programs.quickshell.package}/bin/quickshell -p "$HOME/.config/quickshell/rise/Lock.qml"
    '';
  };

  # Quickshell takes its icon theme from QS_ICON_THEME at startup.
  iconEnv = pkgs.writeShellApplication {
    name = "rise-icon-env";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      if command -v dots-appearance >/dev/null 2>&1; then
        icons=$(timeout 5 dots-appearance state 2>/dev/null | jq -r '.effective.icons // .look.icons // empty' 2>/dev/null || true)
        if [[ $icons =~ ^[A-Za-z0-9._+-]+$ ]]; then
          export QS_ICON_THEME="$icons"
        fi
      fi
      exec "$@"
    '';
  };
in
{
  home.packages = paths.helpers ++ [
    paths.voxtype
    dotsLock
    paths.dotsShims
  ];

  systemd.user.services.quickshell = {
    Unit = {
      PartOf = [ "hyprland-session.target" ];
      # quickshell is the tray's StatusNotifierWatcher: a restart on every
      # switch drops apps that only register at startup (Discord/Electron).
      # With dots.liveConfig the QML live-reloads from the checkout. In pure
      # mode (the default) the bar keeps watching the previous generation's
      # store files, so QML changes, like package/env changes, show only
      # after `systemctl --user restart quickshell`.
      X-SwitchMethod = "keep-old";
    };
    Service = {
      Environment = [
        "PATH=${paths.servicePath}"
        "DOTS_SHELL_PATH=${config.xdg.configHome}/quickshell/rise"
        # theme pickers list ''${DOTS_DIR}/config/themes
        "DOTS_DIR=${config.dots.src}"
        # the checkout itself (the menu's rebuild entries); DOTS_DIR is the
        # store copy when liveConfig is off
        "DOTS_REPO=${config.dots.repoPath}"
        "QML_IMPORT_PATH=${paths.qmlImportPath}"
        "QT_PLUGIN_PATH=${paths.qtPluginPath}"
        # video wallpapers: VA-API frames can't be exported as textures on the
        # NVIDIA driver (a warning per frame); copy them over instead
        "QT_DISABLE_HW_TEXTURES_CONVERSION=1"
        # single shared GL context across all PanelWindows instead of one
        # QSGRenderThread + EGL context per window (~50-100 MB VRAM each on NVIDIA)
        "QSG_RENDER_LOOP=basic"
      ];
      Slice = "app-graphical.slice";
      # rise/ext keeps its settings here and its caches (palettes, favourites,
      # lock stats) under ~/.cache/quickshell; FileView won't create folders
      ExecStartPre = [
        "${pkgs.coreutils}/bin/mkdir -p %S/dots/shell/ext %S/dots/indicators %C/quickshell"
        "${pkgs.coreutils}/bin/touch %S/dots/indicators/screenrecord"
      ];
      # tray apps and MPRIS players with broken D-Bus properties logged a
      # warning on every update (~80 an hour); nothing here can act on them
      ExecStart = lib.mkForce "${iconEnv}/bin/rise-icon-env ${thpOff}/bin/thp-off ${config.programs.quickshell.package}/bin/quickshell --config rise --log-rules quickshell.dbus.properties.warning=false";
      # soft backstop: the bar idles at ~300–450 MB; past this the kernel
      # reclaims/throttles the cgroup instead of letting a runaway helper (a
      # thumbnail batch, a leak) push the whole session into swap
      MemoryHigh = "2G";
      KillMode = "process";
      ExecStopPost = [
        "-${reapHelpers}/bin/dots-quickshell-reap-helpers"
      ];
      RestartSec = 2;
    };
  };
}
