{
  pkgs,
  config,
  ...
}:
let
  common = import ./lib.nix { inherit pkgs config; };

  # Files what beets doesn't know yet, then fills in cover art and lyrics for
  # the whole library. Safe to rerun: each step skips what's already done.
  music-tidy = pkgs.writeShellApplication {
    name = "music-tidy";
    runtimeInputs = [
      config.programs.beets.package
      pkgs.util-linux
      pkgs.gnugrep
      pkgs.findutils
      pkgs.coreutils
    ];
    text = ''
      ${common.lockDir}
      lock="$lock_dir/slsk-import.lock" # one beets run at a time
      lib="${config.xdg.dataHome}/beets/library.db"
      exec 9>"$lock"
      flock 9

      echo "== filing music beets doesn't know yet"
      # `unimported` ignores beets' `ignore` list: leave the compilations alone here
      # only music counts: `unimported` also lists stray clutter and hidden
      # files, which would mark a folder untagged and re-import a library album
      mapfile -t files < <(beet unimported | grep -v '^${config.programs.beets.settings.directory}/playlists/' |
        grep -viE '${common.clutter}' | grep -vE '/\.[^/]*$|~$')
      # files grouped by folder in one pass; never include the library root
      # itself, or a stray file there would collapse the whole library into one
      # `beet import` target
      music_root="${config.programs.beets.settings.directory}"
      declare -A byDir=()
      for f in "''${files[@]}"; do
        [ -n "$f" ] || continue
        dir="''${f%/*}"
        if [ "$dir" = "$music_root" ]; then
          echo "stray file at library root (skipped; move into an album folder): $f" >&2
          continue
        fi
        byDir["$dir"]+="$f"$'\n'
      done
      # `beet import DIR` walks subfolders too, so a folder inside one already
      # listed is covered by it; its files are checked with the parent's
      mapfile -t all < <(printf '%s\n' "''${!byDir[@]}" | grep . | sort)
      dirs=()
      for d in "''${all[@]}"; do
        [ "''${#dirs[@]}" -gt 0 ] && [[ $d == "''${dirs[-1]}"/* ]] && continue
        dirs+=("$d")
      done
      untagged=()
      for d in "''${dirs[@]}"; do
        mine=()
        for k in "''${all[@]}"; do
          if [ "$k" = "$d" ] || [[ $k == "$d"/* ]]; then
            mapfile -t -O "''${#mine[@]}" mine < <(printf '%s' "''${byDir[$k]}")
          fi
        done
        # as slsk-import: split by album (-g) only when the folder holds more
        # than one album tag, or a compilation splits into one album per artist
        group=(-g)
        if ${common.python}/bin/python3 -I ${../../scripts/audio-tagged.py} --one-album "''${mine[@]}"; then
          group=()
        fi
        # MusicBrainz where the match is clear, the files' own tags otherwise,
        # but only when every file has artist and album tags: untagged files
        # filed as-is land in the library as "_/[id]/00.flac"
        fallback=()
        if ${common.python}/bin/python3 -I ${../../scripts/audio-tagged.py} "''${mine[@]}" 2>/dev/null; then
          fallback=(--quiet-fallback=asis)
        else
          untagged+=("$d")
        fi
        beet import -q "''${group[@]}" "''${fallback[@]}" "$d" </dev/null || true
      done
      if [ "''${#untagged[@]}" -gt 0 ]; then
        echo "untagged files, filed only where MusicBrainz matched; tag the rest by hand:"
        printf '  %s\n' "''${untagged[@]}"
      fi

      echo "== cover art: fetch what's missing, put it in the files"
      beet fetchart -q || true
      beet embedart -y || true

      echo "== lyrics"
      beet lyrics || true
      ${common.python}/bin/python3 -I ${../../scripts/music-lyrics.py} "$lib"
    '';
  };
in
{
  home.packages = [ music-tidy ];
}
