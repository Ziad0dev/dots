{
  config,
  lib,
  pkgs,
}:
let
  homeDir = config.home.homeDirectory;

  shimNames = [
    "dots-audio-input-mute"
    "dots-brightness-display"
    "dots-capture-screenrecording"
    "dots-hw-display"
    "dots-launch-audio"
    "dots-launch-bluetooth"
    "dots-launch-floating-terminal-with-presentation"
    "dots-launch-or-focus-tui"
    "dots-launch-wifi"
    "dots-screenrecord-filename"
    "dots-shell"
    "dots-swayosd-brightness"
    "dots-swayosd-client"
    "dots-theme-bg-set"
    "dots-theme-set"
    "dots-toggle-idle"
    "dots-toggle-notification-silencing"
    "dots-tz-select"
    "dots-update"
    "dots-update-available"
    "dots-voxtype-config"
    "dots-voxtype-model"
    "dots-updates"
    "dots-weather"
    "dots-weather-status"
    "dots-llm"
    "dots-mounts"
    "dots-qbt"
  ];

  setWallpaper = pkgs.writeShellApplication {
    name = "dots-set-wallpaper";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      imagemagick
      jq
      util-linux
    ];
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-set-wallpaper "$@"'';
  };

  currentWallpaper = pkgs.writeShellApplication {
    name = "dots-current-wallpaper";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
    ];
    text = builtins.readFile ../../scripts/dots-current-wallpaper.sh;
  };

  voxtype = pkgs.writeShellApplication {
    name = "voxtype";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnugrep
      gnused
      libnotify
      pipewire
      util-linux
      wl-clipboard
      wtype
    ];
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli voxtype "$@"'';
  };

  # tz offsets, reminders, disk speed test, remote sessions (Omarchy-style bar tools)
  barTools = pkgs.writeShellApplication {
    name = "dots-bar-tools";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      jq
      libnotify
      systemd
      util-linux
    ];
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-bar-tools "$@"'';
  };

  # per-workspace tiling/scrolling/floating (config/hypr/lib/workspace_modes.lua);
  # hyprctl comes from the session, matching the running compositor
  layout = pkgs.writeShellApplication {
    name = "dots-layout";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
      jq
      libnotify
    ];
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-layout "$@"'';
  };

  helpers = [
    setWallpaper
    currentWallpaper
    barTools
    layout
  ];

  compatBase = pkgs.writeShellApplication {
    name = "dots-compat";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      findutils
      fzf
      gnugrep
      ghostty
      libnotify
      procps
      slurp
      systemd
      wireplumber
      git
      nix
      jq
    ];
    # the checkout dots-update rebuilds from and dots-updates reads flake.lock of
    text = ''
      export DOTS_REPO="''${DOTS_REPO:-${config.dots.repoPath}}"
      exec ${pkgs.dots-cli}/bin/dots-cli compat "$0" "$@"
    '';
  };

  # every shim is the same script; $0 selects the branch
  dotsShims = pkgs.runCommandLocal "dots-shims" { } ''
    mkdir -p $out/bin
    for n in ${lib.escapeShellArgs shimNames}; do
      ln -s ${compatBase}/bin/dots-compat $out/bin/$n
    done
  '';

  risePath = lib.makeBinPath (
    helpers
    ++ (with pkgs; [
      bash
      coreutils
      curl # SyncedLyrics (lrclib.net)
      dots-cli
      ffmpegthumbnailer
      findutils
      gawk
      gnugrep
      gnused
      imagemagick
      jq
      libnotify
      pamixer
      procps
      pulseaudio
      socat
      systemd
      util-linux
      vips # qs-thumb: picker thumbnails without ImageMagick's multi-GB peaks
      wireplumber
      xdg-user-dirs
      # rise/ext (ported from dhrruvsharma/shell):
      ffmpeg # wallpaper-still: a still frame of a video wallpaper
      lua5_5 # keybinds editor: reads/validates hyprland.lua like Hyprland's Lua 5.5
      matugen # wallpaper picker: each card's scheme (dry run, as themectl auto)
      (python3.withPackages (p: [ p.pygobject3 ])) # keybinds.py, palettes, BlueZ pairing agent
    ])
  );

  servicePath = "${risePath}:${dotsShims}/bin:/etc/profiles/per-user/${config.home.username}/bin:${homeDir}/.nix-profile/bin:/run/wrappers/bin:/run/current-system/sw/bin";

  # Caelestia.Blobs: the SDF frame + melting panel backgrounds
  # rise/ext: Qt5Compat.GraphicalEffects (window switcher) and
  # QtMultimedia (video wallpapers; its ffmpeg backend is a plugin)
  qmlImportPath = lib.concatMapStringsSep ":" (p: "${p}/${pkgs.qt6.qtbase.qtQmlPrefix}") [
    pkgs.caelestia-blobs
    pkgs.qt6.qt5compat
    pkgs.qt6.qtmultimedia
  ];

  # qtimageformats: the WebP decoder (many wallpapers are WebP saved as .png)
  qtPluginPath = lib.concatMapStringsSep ":" (p: "${p}/${pkgs.qt6.qtbase.qtPluginPrefix}") [
    pkgs.qt6.qtmultimedia
    pkgs.qt6.qtimageformats
  ];
in
{
  inherit
    helpers
    voxtype
    dotsShims
    servicePath
    qmlImportPath
    qtPluginPath
    ;
}
