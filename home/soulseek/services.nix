{
  lib,
  pkgs,
  config,
  ...
}:
let
  common = import ./lib.nix { inherit pkgs config; };
  slsk-import = import ./slsk-import.nix { inherit pkgs config; };

  # Bought albums: every zip of audio that lands in ~/Downloads (a Bandcamp or
  # Qobuz purchase) is unpacked and handed to beets, then filed under
  # ~/Downloads/imported-music so it is kept but not picked up twice. The
  # music-buy-import path unit below runs this whenever the folder changes.
  music-buy-import = pkgs.writeShellApplication {
    name = "music-buy-import";
    runtimeInputs = [
      slsk-import
      pkgs.unzip
      pkgs.coreutils
      pkgs.findutils
      pkgs.gnugrep
      pkgs.util-linux
      pkgs.libnotify
    ];
    text = ''
      downloads="''${1:-$HOME/Downloads}"
      ${common.lockDir}
      exec 9>"$lock_dir/music-buy-import.lock"
      flock -n 9 || exit 0

      work=""
      trap 'if [ -n "''${work:-}" ]; then rm -rf -- "$work"; fi' EXIT
      mkdir -p ${common.staging}

      sleep 3   # let the browser finish renaming its partial file
      while IFS= read -r -d "" zip; do
        # only archives that are mostly music; a game mod with a few sound
        # files, or anything else in Downloads, is left alone
        files="$(unzip -Z1 "$zip" 2>/dev/null | grep -v '/$' || true)"
        audio="$(grep -ciE '\.(flac|mp3|m4a|wav|aiff?|ogg|opus)$' <<<"$files" || true)"
        total="$(grep -c . <<<"$files" || true)"
        [ "$audio" -gt 0 ] && [ $((audio * 2)) -ge "$total" ] || continue
        # still being written (or damaged): the next change to the folder retries
        unzip -tqq "$zip" >/dev/null 2>&1 || continue

        name="$(basename "$zip")"
        name="''${name%.[zZ][iI][pP]}"
        work="$(mktemp -d ${common.staging}/.buy.XXXXXX)"
        # </dev/null: beets must not read the rest of this loop's file list
        if unzip -qq "$zip" -d "$work/$name" </dev/null; then
          mkdir -p "$downloads/imported-music"
          kept="$downloads/imported-music/$(basename "$zip")"
          # bought twice, or re-downloaded: keep both, or it would import forever
          [ -e "$kept" ] && kept="$kept.$(date +%s)"
          mv -- "$zip" "$kept"
          IMPORT_APP="Music purchases" slsk-import "$work/$name" </dev/null || true
        else
          notify-send -a "Music purchases" "Couldn't unpack $name" "left in $downloads" || true
        fi
        rm -rf -- "$work"
        work=""
      done < <(find "$downloads" -maxdepth 1 -type f -iname '*.zip' -print0)
    '';
  };
in
{
  home.packages = [ music-buy-import ];

  systemd.user.paths.music-buy-import = {
    Unit.Description = "Watch Downloads for bought albums";
    Path.PathChanged = "%h/Downloads";
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.music-buy-import = {
    Unit = {
      Description = "Import bought albums from Downloads into beets";
      RequiresMountsFor = [ "/mnt/media" ];
      ConditionPathExists = "/mnt/media/music";
    };
    Service = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      ExecStart = "${music-buy-import}/bin/music-buy-import";
    };
  };

  # launchers start Nicotine+ through nicotine-vpn (the same file name as
  # the package's entry, so this one replaces it)
  xdg.desktopEntries."org.nicotine_plus.Nicotine" = {
    name = "Nicotine+";
    genericName = "Soulseek Client";
    comment = "Graphical client for the Soulseek peer-to-peer network";
    icon = "org.nicotine_plus.Nicotine";
    exec = "nicotine-vpn";
    terminal = false;
    categories = [
      "Network"
      "FileTransfer"
      "P2P"
      "GTK"
    ];
    startupNotify = true;
  };

  # Nicotine+ owns its config file and defaults to dark_mode = False; flip it
  # on activation only while the client isn't running so it won't be overwritten.
  home.activation.nicotineDarkMode = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cfg="${config.xdg.configHome}/nicotine/config"
    if [[ ! -v DRY_RUN ]] && [ -f "$cfg" ] \
      && ! ${pkgs.procps}/bin/pgrep -f 'bin/\.?nicotine' >/dev/null 2>&1 \
      && ${pkgs.gnugrep}/bin/grep -q '^dark_mode = False$' "$cfg"; then
      cp -p "$cfg" "$cfg.bak"
      ${pkgs.gnused}/bin/sed -i 's|^dark_mode = False$|dark_mode = True|' "$cfg"
    fi
  '';

  systemd.user.services.soulseek-rs = {
    Unit = {
      Description = "Soulseek session shared by every soulseek-rs command";
      RequiresMountsFor = [ "/mnt/media" ];
      ConditionPathExists = "/run/secrets/soulseek-password";
      StartLimitIntervalSec = 3600;
      StartLimitBurst = 6;
    };
    Service = {
      ExecStart = "${pkgs.soulseek-rs}/bin/soulseek-rs daemon";
      Environment = [
        "SOULSEEK_SERVER=server.slsknet.org:2242"
        "SOULSEEK_LISTENER_PORT=2234"
      ];
      Restart = "on-failure";
      RestartSec = 120;
    };
  };
}
