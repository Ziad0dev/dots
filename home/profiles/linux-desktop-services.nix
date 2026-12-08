{
  config,
  lib,
  pkgs,
  username,
  ...
}:

{
  # a new Zen profile starts without the dots chrome CSS; link it on every
  # switch (idempotent, and a missing profile is not an error here)
  home.activation.zenTheme = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [[ ! -v DRY_RUN ]]; then
      ${pkgs.dots-cli}/bin/dots-cli zen-theme-link >/dev/null 2>&1 || true
    fi
  '';

  # A switch points ~/.config/hypr at a new store path, but Hyprland only
  # watches the files it loaded: without a reload it keeps the old config,
  # binds included. Reload every running instance (none: nothing to do).
  home.activation.hyprlandReload = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [[ ! -v DRY_RUN ]]; then
      hc=/run/current-system/sw/bin/hyprctl
      [ -x "$hc" ] || hc=$(command -v hyprctl || true)
      if [ -n "$hc" ]; then
        for sock in /run/user/"$(id -u)"/hypr/*/.socket.sock; do
          [ -S "$sock" ] || continue
          HYPRLAND_INSTANCE_SIGNATURE=$(basename "$(dirname "$sock")") "$hc" reload >/dev/null 2>&1 || true
        done
      fi
    fi
  '';

  # Calibre keeps its library path in a file it rewrites itself, so seed it
  # only when unset instead of managing the file.
  home.activation.calibreLibrary = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [[ ! -v DRY_RUN ]]; then
      f="$HOME/.config/calibre/global.py.json"
      mkdir -p "$(dirname "$f")"
      [ -s "$f" ] || echo '{}' > "$f"
      if ${lib.getExe pkgs.jq} '.library_path //= "/mnt/media/books"' "$f" > "$f.tmp"; then
        mv "$f.tmp" "$f"
      else
        rm -f "$f.tmp"
      fi
    fi
  '';

  # mic processing for the USB boom mic (presets in ../easyeffects.nix); output stays untouched
  services.easyeffects.enable = true;
  services.cliphist.enable = true;
  services.ssh-agent.enable = true;

  systemd.user.targets.hyprland-session = {
    Unit = {
      Description = "Hyprland session";
      Documentation = [ "man:systemd.special(7)" ];
      BindsTo = [ "graphical-session.target" ];
      Wants = [ "graphical-session-pre.target" ];
      After = [ "graphical-session-pre.target" ];
      PropagatesStopTo = [ "graphical-session.target" ];
    };
  };

  systemd.user.services.hypridle = {
    Unit = {
      Description = "hypridle";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
      StartLimitIntervalSec = 180;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStart = "${pkgs.hypridle}/bin/hypridle";
      ExecStartPost = "${pkgs.bash}/bin/sh -c 'rm -f %S/dots/indicators/stay-awake'";
      ExecStopPost = "${pkgs.bash}/bin/sh -c 'mkdir -p %S/dots/indicators && touch %S/dots/indicators/stay-awake'";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  services.pass-secret-service = {
    enable = true;
    storePath = "${config.home.homeDirectory}/.password-store";
  };
  services.udiskie = {
    enable = true;
    automount = true;
    notify = true;
    tray = "auto";
  };
  services.mpd = {
    enable = true;

    musicDirectory = "/mnt/media/music";
    network = {
      listenAddress = "127.0.0.1";
      port = 6600;
      startWhenNeeded = true;
    };
    extraConfig = ''
      restore_paused "yes"
      # rescan by itself when files land in the music folder (beets imports,
      # Soulseek, purchases) instead of waiting for `mpc update`
      auto_update "yes"

      audio_output {
        type "pipewire"
        name "PipeWire"
      }

      # outputs tied to this machine's hardware (the bit-perfect DAC output
      # names the card), kept out of this public repo
      include_optional "${config.xdg.configHome}/dots-local/mpd.conf"
    '';
  };

  systemd.user.services.mpd = {
    Unit.RequiresMountsFor = [ "/mnt/media" ];
    # auto_update walks the whole library to set up its file watches before
    # mpd reports ready. From the cold USB drive after a boot that ran past
    # the default 90 s; the timeout then killed mpd (another 90 s) and the
    # restart walked it all again, minutes without music. Give the walk room,
    # and don't let a busy mpd hold up shutdown.
    Service = {
      TimeoutStartSec = "5min";
      TimeoutStopSec = 20;
    };
  };

  services.mpdris2 = {
    enable = true;
    settings.Connection.host = "127.0.0.1";
    settings.Bling.notify = true;
    settings.Bling.mmkeys = true;
  };

  systemd.user.services."app-com.mitchellh.ghostty" = {
    Unit = {
      Description = "Ghostty";
      After = [
        "hyprland-session.target"
        "dbus.socket"
      ];
      Requires = [ "dbus.socket" ];
      PartOf = [ "hyprland-session.target" ];
      X-SwitchMethod = "keep-old";
    };
    Service = {
      Type = "notify-reload";
      ReloadSignal = "SIGUSR2";
      BusName = "com.mitchellh.ghostty";
      Environment = [
        "PATH=/run/wrappers/bin:/etc/profiles/per-user/${username}/bin:${config.home.homeDirectory}/.nix-profile/bin:/run/current-system/sw/bin"
      ];
      ExecStart = "${pkgs.ghostty}/bin/ghostty --gtk-single-instance=true --initial-window=false --quit-after-last-window-closed=false";
      Slice = "app-graphical.slice";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };
}
