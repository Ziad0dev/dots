{
  config,
  lib,
  pkgs,
  ...
}:
let
  script =
    name: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text = builtins.readFile (../../scripts + "/${name}.sh");
    };

  cliScript =
    name: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text = ''exec ${pkgs.dots-cli}/bin/dots-cli ${name} "$@"'';
    };

  look = cliScript "dots-look" (
    with pkgs;
    [
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      fuzzel
      libnotify
    ]
  );

  # SUPER + ALT + Space: everything in one menu (Omarchy's); the programs its
  # entries run are the ones their own keys run, installed with them
  # qs, ghostty, hyprctl, bemoji, nh and flatpak come from the session: they
  # must be the running bar's, terminal's and compositor's own
  menu = pkgs.writeShellApplication {
    name = "dots-menu";
    runtimeInputs = with pkgs; [
      coreutils
      fuzzel
      libnotify
      systemd
      util-linux
      xdg-utils
    ];
    text = ''
      export DOTS_DIR="''${DOTS_DIR:-${config.dots.repoPath}}"
      exec ${pkgs.dots-cli}/bin/dots-cli dots-menu "$@"
    '';
  };

  webapp = cliScript "dots-webapp" (
    with pkgs;
    [
      coreutils
      curl
      file
      gnused
    ]
  );

  # drawn by the bar (rise/Screensaver.qml); qs comes from the session, like
  # dots-menu's: it must be the running bar's own
  screensaver = script "dots-screensaver" (with pkgs; [ coreutils ]);

  # Koenigsegg "Ghost Mode" & multi-slide showcase gallery; qs and hyprctl come
  # from the running session
  ghost = cliScript "dots-ghost" (
    with pkgs;
    [
      coreutils
      grim
      jq
    ]
  );

  appearance = pkgs.writeShellApplication {
    name = "dots-appearance";
    runtimeInputs = with pkgs; [
      coreutils
      dconf
      diffutils
      findutils
      fontconfig
      gawk
      gnugrep
      gnused
      jq
      procps
    ];
    text = ''
      export DOTS_DIR="''${DOTS_DIR:-${config.dots.src}}"
      exec ${pkgs.dots-cli}/bin/dots-cli dots-appearance "$@"
    '';
  };

  songrec = cliScript "dots-songrec" (
    with pkgs;
    [
      coreutils
      gawk
      gnused
      jq
      libnotify
      pipewire
      pkgs.songrec
      wireplumber
      wl-clipboard
    ]
  );

  shot = cliScript "dots-shot" (
    with pkgs;
    [
      coreutils
      gnugrep
      grim
      hyprpicker
      jq
      libnotify
      satty
      slurp
      wl-clipboard
      xdg-user-dirs
      xdg-utils
    ]
  );

  # tesseract comes from ../documents.nix (trimmed build shared with ocrmypdf)
  ocr = script "dots-ocr" (
    with pkgs;
    [
      coreutils
      gawk
      gnused
      grim
      libnotify
      slurp
      wl-clipboard
    ]
  );

  lens = script "dots-lens" (
    with pkgs;
    [
      grim
      libnotify
      slurp
      util-linux
      wl-clipboard
      xdg-utils
    ]
  );

  mediaClip = cliScript "dots-media-clip" (
    with pkgs;
    [
      coreutils
      libnotify
      util-linux
      wl-clipboard
      xdg-user-dirs
      yt-dlp
    ]
  );

  micMode = cliScript "dots-mic-mode" (
    with pkgs;
    [
      coreutils
      easyeffects
      libnotify
      procps
    ]
  );

  mono = cliScript "dots-mono" (
    with pkgs;
    [
      coreutils
      gawk
      gnused
      jq
      libnotify
      pipewire
      systemd
      wireplumber
    ]
  );

  # travels the checkout, so it gets repoPath rather than dots.src
  timemachine = pkgs.writeShellApplication {
    name = "dots-timemachine";
    runtimeInputs = with pkgs; [
      coreutils
      fzf
      gawk
      git
      gnused
    ];
    text = ''
      export DOTS_DIR="''${DOTS_DIR:-${config.dots.repoPath}}"
      exec ${pkgs.dots-cli}/bin/dots-cli dots-timemachine "$@"
    '';
  };

  gif = cliScript "dots-gif" (
    with pkgs;
    [
      coreutils
      ffmpeg
    ]
  );

  wallpapers = cliScript "dots-wallpapers" (
    with pkgs;
    [
      coreutils
      findutils
      gawk
      git
      gnugrep
    ]
  );
in
{
  home.packages = [
    look
    menu
    webapp
    screensaver
    ghost
    # LocalSend: files and text to phones and computers on the LAN (its
    # port is opened on the LAN interface in modules/lan.nix)
    pkgs.localsend
    appearance
    songrec
    lens
    shot
    ocr
    mediaClip
    micMode
    mono
    timemachine
    gif
    wallpapers
    pkgs.songrec
  ];

  # qt5ct/qt6ct.conf and fontconfig come from dots-appearance, and
  # home-manager's own dconf values (gtk, pointerCursor) would otherwise
  # undo your icon/cursor/font choices on every switch
  home.activation.dotsAppearance = lib.hm.dag.entryAfter [ "linkGeneration" "dconfSettings" ] ''
    if [[ ! -v DRY_RUN ]]; then
      export DBUS_SESSION_BUS_ADDRESS="''${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"
      ${appearance}/bin/dots-appearance apply --quiet || true
    fi
  '';
}
