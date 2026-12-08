{
  config,
  pkgs,
  username,
  ...
}:
{
  imports = [
    ./scripts.nix
    ./tidy.nix
    ./import.nix
    ./services.nix
  ];

  xdg.dataFile."nicotine/plugins/dots_bridge".source = ../../scripts/nicotine-bridge;
  xdg.configFile."soulseek-rs/config.toml".text = ''
    username = "${username}"
    password_cmd = "cat /run/secrets/soulseek-password"
  '';

  programs.beets = {
    enable = true;
    settings = {
      directory = "/mnt/media/music";
      library = "${config.xdg.dataHome}/beets/library.db";
      plugins = [
        "musicbrainz"
        "fromfilename"
        "missing"
        "duplicates"
        "fetchart"
        "badfiles"
        "unimported"
        "edit"
        "info"
        "mbsync"
        "lyrics"
        "embedart"
      ];
      ignore = [
        ".*"
        "*~"
        # the compilations in music/playlists are kept as they are, not split
        # up by artist
        "playlists"
        "System Volume Information"
        "lost+found"
        "*.part"
        "superseded"
        "dupes"
      ];
      clutter = [
        "Thumbs.DB"
        ".DS_Store"
        "*.nfo"
        "*.log"
        "*.cue"
        "*.m3u"
        "*.m3u8"
        "*.txt"
        "*.url"
      ];
      match = {
        strong_rec_thresh = 0.10;
        max_rec.missing_tracks = "strong";
        ignored_media = [
          "Data CD"
          "DVD"
          "DVD-Video"
          "DVD-Audio"
          "Blu-ray"
          "HD-DVD"
          "VCD"
          "SVCD"
          "UMD"
          "VHS"
        ];
        preferred = {
          media = [
            "Digital Media"
            "CD"
          ];
          original_year = true;
        };
      };
      musicbrainz.extra_tags = [
        "year"
        "catalognum"
        "country"
        "media"
        "label"
      ];
      import = {
        move = true;
        write = true;
        log = "${config.xdg.dataHome}/beets/import.log";
        quiet_fallback = "skip";
        duplicate_action = "merge";
        incremental = true;
        incremental_skip_later = true;
        bell = true;
      };
      fetchart = {
        auto = true;
        cautious = true;
        minwidth = 500;
        cover_names = [
          "cover"
          "front"
          "folder"
          "art"
          "album"
        ];
      };
      # timed lyrics from LRCLIB (Tauon, rmpc and the bar scroll them), plain
      # ones where it has no timed copy; never replace timed lyrics a file has.
      # No Genius: beets' shared API key is rate-limited (every request 429),
      # so it only added minutes of retries to each import
      lyrics = {
        auto = true;
        synced = true;
        keep_synced = true;
        sources = [ "lrclib" ];
      };
      # the cover goes into the files too (players that don't read cover.jpg,
      # phones, Jellyfin), but never over art a file already carries
      embedart = {
        auto = true;
        ifempty = true;
      };
      unimported.ignore_extensions = [
        "lrc"
        "jpg"
        "jpeg"
        "png"
        "webp"
        "cue"
        "log"
        "nfo"
        "txt"
        "m3u"
        "m3u8"
      ];
      paths = {
        default = "$albumartist/$album%aunique{}/$track $title";
        comp = "Compilations/$album%aunique{}/$track $title";
        singleton = "Non-Album/$artist/$title";
      };
    };
  };

  xdg.dataFile."beets/.keep".text = "";
}
