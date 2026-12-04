{
  config,
  lib,
  pkgs,
  inputs,
  username,
  system,
  dotsLink,
  ...
}:

let
  link = dotsLink;
in
{
  # English only: drop translated man page trees from the user profile
  home.extraProfileCommands = ''
    find $out/share/man -mindepth 1 -maxdepth 1 ! -name 'man[0-9n]*' -exec rm -rf {} + 2>/dev/null || true
  '';

  imports = [
    inputs.nixcord.homeModules.nixcord
    ../nixcord.nix
    inputs.spicetify-nix.homeManagerModules.default
    ../spicetify.nix
    inputs.rex.homeManagerModules.default
    ../emacs.nix
    ../virt-home.nix
    ../gaming-home.nix
    ../documents.nix
    ../quickshell-rise.nix
    ../easyeffects.nix
    ../theming.nix
    ../sway.nix
    ../ai-usage.nix
    ../github-inbox.nix
    ../kvantum.nix
    ../theme-kits.nix
    ../obsidian.nix
    ../cleanup.nix
    ../cloud-backup.nix
    ../email.nix
    ../music-prod.nix
    ../soulseek.nix
    ../reversing.nix
    ../upstream-watch.nix
    ../desktop-tools.nix
    ../phone.nix
    ../flatpak.nix
    ../../flakes/superwhisper/module.nix
  ];

  dots.upstreamWatch.enable = true;
  # alongside voxtype (SUPER + V): Superwhisper holds Right Alt
  services.superwhisper.enable = true;

  # Superlogical Rex CLI + personal user server (Linux desktop GUI not out yet)
  programs.rex.enable = true;
  services.rex.enable = true;

  # Lights up in the bar when a Superwhisper release is newer than the one
  # installed; .github/workflows/superwhisper-update.yml opens the bump PR.
  dots.upstreamWatch.watches.superwhisper = {
    description = "Superwhisper update available";
    url = "https://github.com/superultrainc/superwhisper-linux-releases/releases";
    check = ''
      installed=${config.services.superwhisper.package.version}
      latest=$(curl -fsSL --proto '=https' --max-time 20 https://tux.superwhisper.com/stable.json | jq -er .version) || exit 2
      [[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected version in the manifest"; exit 2; }
      if [ "$latest" != "$installed" ] && [ "$(printf '%s\n' "$installed" "$latest" | sort -V | tail -1)" = "$latest" ]; then
        echo "Superwhisper $latest is out (installed $installed); merge the superwhisper-update PR, then switch"
        exit 0
      fi
      echo "up to date ($installed)"
      exit 1
    '';
  };

  home.sessionVariables = {
    BROWSER = "zen-beta";
    SDL_VIDEODRIVER = "wayland";
    DOCKER_HOST = "unix://$XDG_RUNTIME_DIR/docker.sock";
    # Calibre ignores Qt's dark palette on Linux unless forced via this env var
    CALIBRE_USE_DARK_PALETTE = "1";
  };

  programs.fish.shellAliases = {
    omp-local = "omp --model ollama/qwen3.5:9b";
    omp-inkling = "omp --model ollama/inkling-2-mini";
    claude-local = "env CLAUDE_CODE_MAX_CONTEXT_TOKENS=32768 ollama launch claude --model qwen3.5:9b";
    # Ladybird's Landlock sandbox blocks /nix/store and /run/opengl-driver on NixOS,
    # causing Vulkan/ANGLE/Fontconfig to fall back to CPU; keep pkgs.ladybird cached.
    ladybird-gpu = "Ladybird --disable-sandbox";
  };

  programs.fish.functions.docker = {
    description = "Start the rootless daemon on first use, then run docker";
    body = ''
      if not test -S $XDG_RUNTIME_DIR/docker.sock
          systemctl --user start docker.service; or return
      end
      command docker $argv
    '';
  };

  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    x11.enable = true;
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
  };

  # the GTK theme, icons and cursor in effect are dots-appearance's (the
  # theme's look.conf, then your choices); these are the fallbacks
  gtk = {
    enable = true;
    theme = {
      package = pkgs.adw-gtk3;
      name = "adw-gtk3-dark";
    };
    iconTheme = {
      package = pkgs.candy-icons.overrideAttrs (prev: {
        postInstall = (prev.postInstall or "") + ''
          for f in "$out"/share/icons/*/index.theme; do
            if grep -q '^Inherits=' "$f"; then
              sed -i 's|^Inherits=.*|Inherits=Papirus-Dark,Adwaita,hicolor|' "$f"
            else
              sed -i '/^\[Icon Theme\]/a Inherits=Papirus-Dark,Adwaita,hicolor' "$f"
            fi
          done
        '';
      });
      name = "candy-icons";
    };
    gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
    gtk4.theme = null;
    gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
  };

  # settings.ini is dots-appearance's too: it follows the theme (light/dark,
  # GTK theme, icons, cursor, font) where home-manager's is fixed
  xdg.configFile."gtk-3.0/settings.ini".enable = lib.mkForce false;
  xdg.configFile."gtk-4.0/settings.ini".enable = lib.mkForce false;

  # org/gnome/desktop/interface/color-scheme (light/dark) is themectl's: it
  # follows the theme, and a value here would reset it on every switch

  xdg.desktopEntries.discord = {
    name = "Discord";
    genericName = "Internet Messenger";
    exec = "discord %U";
    icon = "discord";
    terminal = false;
    categories = [
      "Network"
      "InstantMessaging"
    ];
    mimeType = [ "x-scheme-handler/discord" ];
  };

  services.ssh-agent.enable = true;

  # a new Zen profile starts without the dots chrome CSS; link it on every
  # switch (idempotent, and a missing profile is not an error here)
  home.activation.zenTheme = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [[ ! -v DRY_RUN ]]; then
      ${pkgs.bash}/bin/bash ${config.home.homeDirectory}/.config/zen-theme/zen-theme-link.sh >/dev/null 2>&1 || true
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

  home.file = {
    ".config/hypr".source = link "hypr";
    ".config/flameshot".source = link "flameshot";
    ".config/Kvantum/KvGlass".source = link "kvantum/KvGlass";
    ".config/Kvantum/Glass-Kv".source = link "kvantum/Glass-Kv";
    ".config/quickshell".source = link "quickshell";
    ".config/gammastep".source = link "gammastep";
    ".config/rmpc".source = link "rmpc";
    ".config/mpv".source = link "mpv";
    ".config/zen-theme".source = link "zen";
    ".config/nyxt/config.lisp".source = link "nyxt/config.lisp";
    ".config/hyprland-preview-share-picker".source = link "hyprland-preview-share-picker";
    ".omp/agent/models.yml".source = link "omp/models.yml";
    ".omp/agent/config.yml".source = link "omp/config.yml";

    # Helium ships no Widevine; point its component loader at nixpkgs' CDM so DRM
    # sites (Netflix-style players, Tidal, ...) can play. Verify at helium://components.
    ".config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm" = {
      force = true;
      text = builtins.toJSON { Path = "${pkgs.widevine-cdm}/share/google/chrome/WidevineCdm"; };
    };
  };

  # mic processing for the USB boom mic (presets in ../easyeffects.nix); output stays untouched
  services.easyeffects.enable = true;

  home.packages =
    let
      beamPkgs = pkgs.beam.packages.erlang_27;
    in
    (with pkgs; [
      adwaita-icon-theme
      hicolor-icon-theme
      papirus-icon-theme
      ghostty
      hypridle
      hyprpicker
      awww
      cliphist
      bemoji
      fuzzel
      wl-clipboard
      wtype
      grim
      slurp
      satty
      xdg-utils
      zenity
      flameshot
      # tesseract: ../documents.nix (one trimmed build, shared with ocrmypdf)
      zbar
      gammastep
      brightnessctl
      libnotify
      impala
      bluetui
      wiremix
      networkmanager
      playerctl
      glow

      pamixer
      pavucontrol
      mpc
      rmpc
      qpwgraph

      imv
      nemo
      baobab
      # nwg-displays writes monitors.conf/workspaces.conf into $XDG_CONFIG_HOME/hypr
      # on startup; ~/.config/hypr is a read-only Nix store symlink, so point it at
      # ~/.config/dots-local (which is writable and kept out of the public repo).
      (pkgs.symlinkJoin {
        name = "nwg-displays-writable";
        paths = [ pkgs.nwg-displays ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/nwg-displays \
            --run 'mkdir -p "$HOME/.config/dots-local/hypr" && export XDG_CONFIG_HOME="$HOME/.config/dots-local"'
        '';
      })
      vscodium
      lnav
      (mpv.override {
        scripts = [
          mpvScripts.uosc
          mpvScripts.thumbfast
        ];
      })
      qt6.qtwayland
      (obs-studio.override { browserSupport = false; })
      cliamp
      plexamp
      wlopm

      tor
      tor-browser
      ladybird
      feather
      sparrow
      slack
      signal-desktop
      teamspeak6-client
      (element-desktop.override { commandLineArgs = "--password-store=gnome-libsecret"; })
      weechat

      nicotine-plus
      calibre
      gallery-dl

      gcc
      xdotool
      foot
      trashy
      psmisc
    ])
    ++ [
      beamPkgs.erlang
      beamPkgs.elixir
      beamPkgs.elixir-ls
      inputs.zen-browser.packages.${system}.default
      (pkgs.symlinkJoin {
        name = "helium-srgb";
        paths = [ inputs.helium.packages.${system}.default ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          # NVIDIA VA-API video decode (nvidia-vaapi-driver) so Twitch offers all qualities;
          # only set the NVIDIA env vars when the driver is loaded so non-NVIDIA hosts still work.
          # Chromium honours only ONE --enable-features / --disable-features switch, so keep each merged.
          wrapProgram $out/bin/helium \
            --run 'if [ -d /sys/module/nvidia ]; then export LIBVA_DRIVER_NAME=nvidia NVD_BACKEND=direct; fi' \
            --add-flags "--ozone-platform-hint=auto --force-color-profile=srgb" \
            --add-flags "--enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiVideoDecoder,VaapiIgnoreDriverChecks,VaapiOnNvidiaGPUs,WaylandWindowDecorations" \
            --add-flags "--disable-features=WaylandWpColorManagerV1"
        '';
      })
      (pkgs.callPackage ../../pkgs/nyxt { })
      inputs.vm-curator.packages.${system}.default
      inputs.hyprland-preview-share-picker.packages.${system}.default
      inputs.nix-software-center.packages.${system}.nix-software-center
    ];

  services.cliphist.enable = true;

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
