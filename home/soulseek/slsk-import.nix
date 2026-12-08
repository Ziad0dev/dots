{ pkgs, config }:
let
  common = import ./lib.nix { inherit pkgs config; };
in
# Nicotine+ "run command after folder finishes" hook: afterfolder = slsk-import $
# Moves the folder to the staging dir, files it into the library with beets,
# then clears it from staging.
pkgs.writeShellApplication {
  name = "slsk-import";
  runtimeInputs = [
    config.programs.beets.package
    pkgs.systemd
    pkgs.coreutils
    pkgs.findutils
    pkgs.util-linux
    pkgs.libnotify
  ];
  text = ''
    src="''${1:-}"
    [ -d "$src" ] || exit 0
    app="''${IMPORT_APP:-Nicotine+}"
    # Called from Nicotine+ inside its VPN unit (nicotine.service): hand the
    # import to the user manager, or quitting Nicotine+ stops the unit and
    # kills an import halfway through moving files (and beets needn't use
    # the tunnel).
    if grep -q '/nicotine\.service$' /proc/self/cgroup; then
      exec systemd-run --user --collect --quiet \
        --setenv=IMPORT_APP="$app" -- "$0" "$src"
    fi
    log="${config.xdg.stateHome}/slsk-import.log"
    mkdir -p ${common.staging} "$(dirname "$log")"
    exec >>"$log" 2>&1

    name="$(basename "$src")"
    dest="${common.staging}/$name"
    [ -e "$dest" ] && dest="$dest.$(date +%s)"
    echo "== $(date -Is) $src -> $dest"
    mv -- "$src" "$dest"

    # Sets `left` to the files in $dest other than the clutter a release
    # carries (rip logs, DR reports, cue sheets, checksums, scans). It lists
    # what isn't clutter rather than what is audio, so music in a format
    # nobody listed (wma, m4b, mka, ...) keeps the folder. Fails when find
    # does (drive gone, I/O error), and the caller then keeps everything.
    left=()
    scan() {
      local out
      out="$(mktemp)"
      # hidden files (macOS ._* forks, .DS_Store) and *~ are what beets'
      # `ignore` skips, so they'd never leave either
      if ! find "$dest" -regextype posix-extended -type f \
        -not -iregex '${common.clutter}' -not -name '.*' -not -name '*~' -print0 >"$out"; then
        rm -f -- "$out"
        return 1
      fi
      mapfile -d "" left <"$out"
      rm -f -- "$out"
    }

    # one beets run at a time; the library is a single sqlite db
    ${common.lockDir}
    exec 9>"$lock_dir/slsk-import.lock"
    flock 9
    # -g: Nicotine+ names a folder by its last path part, so two albums'
    # "Disc 1" can land in one folder; split it by the files' album tags.
    # Only then: -g groups by artist too, which would split a compilation
    # without album-artist tags into one album per track artist
    group=(-g)
    if scan && [ "''${#left[@]}" -gt 0 ] &&
      ${common.python}/bin/python3 -I ${../../scripts/audio-tagged.py} --one-album "''${left[@]}"; then
      group=()
    fi
    beet import -q "''${group[@]}" "$dest" </dev/null || true
    # what MusicBrainz couldn't match clearly (compilations, samplers, odd
    # rips) is filed by its own tags rather than left here, but only when
    # every file left has artist and album tags: untagged files filed as-is
    # land in the library as "_/[id]/00.flac"
    # (-I: the first pass may have recorded this folder as imported)
    if scan && [ "''${#left[@]}" -gt 0 ] &&
      ${common.python}/bin/python3 -I ${../../scripts/audio-tagged.py} "''${left[@]}"; then
      beet import -q "''${group[@]}" -I --quiet-fallback=asis "$dest" </dev/null || true
    fi
    exec 9>&-
    # once the music is in the library the clutter goes too; a folder that
    # still holds anything else is kept
    if scan && [ "''${#left[@]}" -eq 0 ]; then
      rm -rf -- "$dest"
    fi
    find "$dest" -depth -type d -empty -delete 2>/dev/null || true
    # the Spotify playlists (Tauon, Jellyfin) fill in with what just arrived.
    # Queued, not run here: a batch of folders merges into one refresh, and
    # the beets lock isn't held through a full Jellyfin sync
    systemctl --user start --no-block music-playlists.service || true

    if [ -d "$dest" ]; then
      notify-send -a "$app" "Kept in staging: $name" \
        "beets didn't file all of it (untagged, unmatched or an error); see ${config.xdg.stateHome}/slsk-import.log" || true
    else
      notify-send -a "$app" "Imported: $name" || true
    fi
  '';
}
