{
  lib,
  pkgs,
  inputs,
  system,
  dotsLink,
  ...
}:

let
  link = dotsLink;
  beamPkgs = pkgs.beam.packages.erlang_27;
in
{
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
    ".omp/agent/extensions/harness.ts".source = link "omp/extensions/harness.ts";

    # Helium ships no Widevine; point its component loader at nixpkgs' CDM so DRM
    # sites (Netflix-style players, Tidal, ...) can play. Verify at helium://components.
    ".config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm" = {
      force = true;
      text = builtins.toJSON { Path = "${pkgs.widevine-cdm}/share/google/chrome/WidevineCdm"; };
    };
  };

  home.packages =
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
      wlopm

      tor
      tor-browser
      ladybird
      feather
      sparrow
      signal-desktop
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
      (pkgs.callPackage ../../pkgs/nyxt { })
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
      pkgs.plexamp
      pkgs.slack
      pkgs.teamspeak6-client
    ]
    ++ lib.optionals (inputs.zen-browser.packages ? ${system}) [
      inputs.zen-browser.packages.${system}.default
    ]
    ++ lib.optionals (inputs.helium.packages ? ${system}) [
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
    ]
    ++ lib.optionals (inputs.vm-curator.packages ? ${system}) [
      inputs.vm-curator.packages.${system}.default
    ]
    ++ lib.optionals (inputs.hyprland-preview-share-picker.packages ? ${system}) [
      inputs.hyprland-preview-share-picker.packages.${system}.default
    ]
    ++ lib.optionals (inputs.nix-software-center.packages ? ${system}) [
      inputs.nix-software-center.packages.${system}.nix-software-center
    ];
}
