{
  pkgs,
  config,
  ...
}:
let
  common = import ./lib.nix { inherit pkgs config; };

  album-doctor-src = pkgs.lib.fileset.toSource {
    root = ../../scripts;
    fileset = pkgs.lib.fileset.unions [
      ../../scripts/album-doctor.py
      ../../scripts/album_doctor
    ];
  };

  album-doctor = pkgs.writeShellApplication {
    name = "album-doctor";
    runtimeInputs = [
      pkgs.soulseek-rs
      pkgs.yt-dlp
    ];
    text = ''exec ${common.python}/bin/python3 -I ${album-doctor-src}/album-doctor.py "$@"'';
  };

  music-scout-src = pkgs.lib.fileset.toSource {
    root = ../../scripts;
    fileset = pkgs.lib.fileset.unions [
      ../../scripts/music-scout.py
      ../../scripts/music_scout
    ];
  };

  # new releases from library artists, and similar artists (the bar's media
  # panel calls `music-scout similar --json`); the Spotify export's playlists
  music-scout = pkgs.writeShellApplication {
    name = "music-scout";
    text = ''
      export MUSIC_SCOUT_PLAYLISTS="''${MUSIC_SCOUT_PLAYLISTS:-${common.playlists}}"
      exec ${common.python}/bin/python3 -I ${music-scout-src}/music-scout.py "$@"
    '';
  };

  # Starts Nicotine+. On the desktop it runs inside the Mullvad namespace as
  # nicotine.service (modules/vpn.nix) and this only starts that unit; when
  # the unit can't start (tunnel config missing) it says so rather than
  # falling back to the LAN. Hosts without the unit run Nicotine+ directly.
  nicotine-vpn = pkgs.writeShellApplication {
    name = "nicotine-vpn";
    runtimeInputs = [
      pkgs.nicotine-plus
      pkgs.systemd
      pkgs.libnotify
    ];
    text = ''
      if [ "$(systemctl show -P LoadState nicotine.service 2>/dev/null)" != loaded ]; then
        exec nicotine "$@"
      fi
      # a missing tunnel config fails the unit's condition, which `start`
      # doesn't report: check that it's really running
      if ! systemctl start nicotine.service ||
        ! systemctl is-active --quiet nicotine.service; then
        notify-send -a Nicotine+ "Nicotine+ didn't start" \
          "It only runs through the Mullvad tunnel: see journalctl -u nicotine -u wg" || true
        exit 1
      fi
    '';
  };

  # Open a search tab in Nicotine+, starting it if need be. The Discover panel
  # calls this; scripts/nicotine-bridge is the plugin on the other end.
  slsk-search = pkgs.writeShellApplication {
    name = "slsk-search";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.procps
      pkgs.util-linux
      pkgs.libnotify
    ];
    text = ''
      query="$*"
      [ -n "$query" ] || { echo "usage: slsk-search QUERY" >&2; exit 2; }

      queue="$XDG_RUNTIME_DIR/slsk-search"
      mkdir -p "$queue"
      tmp="$(mktemp "$queue/.XXXXXX")"
      printf '%s' "$query" > "$tmp"
      mv "$tmp" "$queue/$(date +%s%N)"

      # Nicotine+ owns its config file, so the plugin can't be enabled from
      # nix; switch it on here, while the client isn't running to overwrite it.
      cfg="${config.xdg.configHome}/nicotine/config"
      if [ -f "$cfg" ] && ! grep -q dots_bridge "$cfg"; then
        if pgrep -f 'bin/\.?nicotine' >/dev/null; then
          notify-send -a Nicotine+ "Search queued: $query" \
            "Restart Nicotine+ once (or enable Dots Bridge under Preferences › Plugins) to run it." || true
        else
          sed -i "/^\[plugins\]/,/^\[/ s/^enabled = \[/enabled = ['dots_bridge', /" "$cfg"
        fi
      fi

      # starts it if need be (through the VPN on the desktop); a running
      # Nicotine+ picks the query up from the queue
      setsid -f ${nicotine-vpn}/bin/nicotine-vpn >/dev/null 2>&1
    '';
  };

  music-fill = pkgs.writeShellApplication {
    name = "music-fill";
    runtimeInputs = [
      album-doctor
      music-scout
      config.programs.beets.package
      pkgs.findutils
      pkgs.gnugrep
      pkgs.coreutils
      pkgs.flac
      pkgs.util-linux
    ];
    text = ''
      ${common.lockDir}
      # one beets run at a time; also protects staging from concurrent imports
      exec 9>"$lock_dir/slsk-import.lock"
      flock 9
      report="$HOME/music-fill-report.txt"

      clean() {
        find ${common.staging} -name '*.part' -delete
        find ${common.staging} -name '*.flac' -print0 | while IFS= read -r -d "" f; do
          flac -st "$f" 2>/dev/null || { echo "broken: $f"; rm -f -- "$f"; }
        done
      }

      echo "== pass 1: soulseek"
      album-doctor --go --transfer-timeout 120 "$@" || true
      echo "waiting for transfers to settle"
      while find ${common.staging} -type f -mmin -2 -print -quit | grep -q .; do
        sleep 30
      done
      clean
      beet import -q -g ${common.staging} </dev/null || true

      echo "== pass 2: youtube music"
      album-doctor --go --ytmusic "$@" || true
      clean
      beet import -q -g ${common.staging} </dev/null || true

      music-scout playlists --quiet || true

      echo "== report"
      album-doctor "$@" > "$report" 2>/dev/null || true
      tail -n 1 "$report"
      echo "full list: $report"
      echo "left in staging (needs a manual 'beet import -g ${common.staging}'):"
      find ${common.staging} -type f \( -name '*.flac' -o -name '*.mp3' -o -name '*.opus' -o -name '*.m4a' \) \
        -not -path '*/dupes/*' -not -path '*/superseded/*' | wc -l
    '';
  };
in
{
  home.packages = [
    pkgs.soulseek-rs
    pkgs.flac
    pkgs.mp3val
    album-doctor
    nicotine-vpn
    music-fill
    music-scout
    slsk-search
  ];

  # On Repeat follows ListenBrainz (Tauon scrobbles there), so it is remade
  # daily even when nothing was imported
  systemd.user.services.music-playlists = {
    Unit = {
      Description = "Refresh the playlists made from the Spotify export";
      RequiresMountsFor = [ "/mnt/media" ];
      ConditionPathExists = "/mnt/media/music";
    };
    Service = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      ExecStart = "${music-scout}/bin/music-scout playlists --quiet";
    };
  };

  systemd.user.timers.music-playlists = {
    Unit.Description = "Refresh the Spotify-export playlists daily";
    Timer = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
