{ pkgs, config }:
{
  staging = "/mnt/media/slsk";
  # What a release carries besides its music (rip logs, DR reports, cue
  # sheets, checksums, lyrics files, scans, booklets): slsk-import deletes a
  # staging folder once only this is left, music-tidy doesn't count it as
  # music. A find -iregex over the whole path.
  clutter = ".*\\.(txt|log|cue|nfo|m3u8?|pls|sfv|md5|sha1|sha256|crc|ffp|st5|accurip|toc|sfk|lrc|url|ini|db|rtf|html?|md|jpe?g|png|gif|webp|bmp|tiff?|pdf)$";
  # `music-scout playlists` writes here; Tauon reads it (home/flatpak.nix)
  playlists = "/mnt/media/playlists";

  python = pkgs.python3.withPackages (ps: [
    ps.mutagen
    ps.musicbrainzngs
  ]);

  # User-owned lock directory: never fall back to world-writable /tmp.
  lockDir = ''
    lock_dir="''${XDG_RUNTIME_DIR:-${config.xdg.stateHome}/dots}"
    mkdir -p "$lock_dir"
  '';
}
