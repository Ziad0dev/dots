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
      text = builtins.readFile (../scripts + "/${name}.sh");
    };

  pyScript =
    name: python: runtimeInputs:
    pkgs.writeShellApplication {
      inherit name runtimeInputs;
      text = ''exec ${python}/bin/python3 -I ${../scripts + "/${name}.py"} "$@"'';
    };

  look = script "dots-look" (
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
      DOTS_DIR="''${DOTS_DIR:-${config.dots.repoPath}}"
    ''
    + builtins.readFile ../scripts/dots-menu.sh;
  };

  webapp = script "dots-webapp" (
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
  ghost = script "dots-ghost" (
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
    ''
    + builtins.readFile ../scripts/dots-appearance.sh;
  };

  songrec = script "dots-songrec" (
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

  shot = script "dots-shot" (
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

  mediaClip = script "dots-media-clip" (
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

  micMode = script "dots-mic-mode" (
    with pkgs;
    [
      coreutils
      easyeffects
      libnotify
      procps
    ]
  );

  voice =
    let
      # Pinned to a commit: under resolve/main the files change whenever
      # upstream retrains or re-exports a voice, which breaks these hashes.
      base = "https://huggingface.co/rhasspy/piper-voices/resolve/e7229f7d33a10e145e109b886d661984201ac3c4/en/en_US/amy/medium/en_US-amy-medium";
    in
    {
      model = pkgs.fetchurl {
        url = "${base}.onnx";
        hash = "sha256-s6bke1e4x/vmoM4lGBYaUPWanN2KUINcAssCvdYgbBg=";
      };
      config = pkgs.fetchurl {
        url = "${base}.onnx.json";
        hash = "sha256-laI+tNQpCdON9zu5rH9F9Zfb/N4tG/lSb96vVGaXfXc=";
      };
    };

  usbVoice = pkgs.runCommand "dots-usb-voice" { nativeBuildInputs = [ pkgs.piper-tts ]; } ''
    mkdir -p $out voice
    ln -s ${voice.model} voice/en_US-amy-medium.onnx
    ln -s ${voice.config} voice/en_US-amy-medium.onnx.json
    echo "USB device plugged in." | piper -m voice/en_US-amy-medium.onnx -f $out/device-added.wav
    echo "USB device unplugged." | piper -m voice/en_US-amy-medium.onnx -f $out/device-removed.wav
  '';

  usbSound = pkgs.writeShellApplication {
    name = "dots-usb-sound";
    runtimeInputs = with pkgs; [
      coreutils
      pipewire
      systemd
    ];
    runtimeEnv.DOTS_SOUNDS = "${usbVoice}";
    text = builtins.readFile ../scripts/dots-usb-sound.sh;
  };

  mono = script "dots-mono" (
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
      DOTS_DIR="''${DOTS_DIR:-${config.dots.repoPath}}"
    ''
    + builtins.readFile ../scripts/dots-timemachine.sh;
  };

  gif = script "dots-gif" (
    with pkgs;
    [
      coreutils
      ffmpeg
    ]
  );

  wallpapers = script "dots-wallpapers" (
    with pkgs;
    [
      coreutils
      findutils
      gawk
      git
      gnugrep
    ]
  );

  diskio = pyScript "dots-diskio" pkgs.python3 [ ];

  screentime = pyScript "dots-screentime" pkgs.python3 [ pkgs.procps ];

  # depth wallpapers: rembg's isnet-general-use model, pinned here so rembg
  # never downloads it (it checks the file's md5 and finds it in U2NET_HOME)
  depthModels = pkgs.linkFarm "dots-depth-models" [
    {
      name = "isnet-general-use.onnx";
      path = pkgs.fetchurl {
        url = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/isnet-general-use.onnx";
        hash = "sha256-YJIOmcRUZPK6V77irQjJGaUrv4UnOelpR/u0NYwNlko=";
      };
    }
  ];
  depth = pkgs.writeShellApplication {
    name = "dots-depth";
    text = ''
      export U2NET_HOME=${depthModels}
      exec ${
        pkgs.python3.withPackages (ps: [
          ps.rembg
          ps.pillow
        ])
      }/bin/python3 -I ${../scripts/dots-depth.py} "$@"
    '';
  };

  say =
    pyScript "dots-say"
      (pkgs.python3.withPackages (ps: [
        ps.kokoro
        ps.spacy-models.en_core_web_sm
      ]))
      (
        with pkgs;
        [
          libnotify
          pipewire
          wl-clipboard
        ]
      );
in
{
  options.dots.tts.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Install dots-say (Kokoro text to speech). Pulls in torch and spaCy.";
  };

  config = {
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
      usbSound
      mono
      timemachine
      gif
      wallpapers
      diskio
      screentime
      depth
      pkgs.songrec
    ]
    ++ lib.optional config.dots.tts.enable say;

    # qt5ct/qt6ct.conf and fontconfig come from dots-appearance, and
    # home-manager's own dconf values (gtk, pointerCursor) would otherwise
    # undo your icon/cursor/font choices on every switch
    home.activation.dotsAppearance = lib.hm.dag.entryAfter [ "linkGeneration" "dconfSettings" ] ''
      if [[ ! -v DRY_RUN ]]; then
        export DBUS_SESSION_BUS_ADDRESS="''${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"
        ${appearance}/bin/dots-appearance apply --quiet || true
      fi
    '';

    systemd.user.services.dots-usb-sound = {
      Unit = {
        Description = "Play a sound when USB devices are plugged or unplugged";
        PartOf = [ "hyprland-session.target" ];
        After = [ "hyprland-session.target" ];
        StartLimitIntervalSec = 180;
        StartLimitBurst = 5;
      };
      Service = {
        ExecStart = "${usbSound}/bin/dots-usb-sound watch";
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
        LockPersonality = true;
        RestrictNamespaces = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_NETLINK"
        ];
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };

    systemd.user.services.dots-screentime = {
      Unit = {
        Description = "Record focused-app time from Hyprland";
        PartOf = [ "hyprland-session.target" ];
        After = [ "hyprland-session.target" ];
        StartLimitIntervalSec = 180;
        StartLimitBurst = 5;
      };
      Service = {
        ExecStart = "${screentime}/bin/dots-screentime daemon";
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
        LockPersonality = true;
        RestrictNamespaces = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };
  };
}
