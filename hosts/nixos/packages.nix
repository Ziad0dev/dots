{
  lib,
  pkgs,
  inputs,
  ...
}:

{
  # Use nixpkgs' cached pkgs.hyprland (cache.nixos.org) instead of the git-HEAD
  # flake so updates never trigger a local C++ rebuild of Hyprland.
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-wlr
    ];
    config = {
      common.default = [
        "hyprland"
        "gtk"
      ];
      hyprland = {
        default = [
          "hyprland"
          "gtk"
        ];
        "org.freedesktop.impl.portal.ScreenCast" = [ "hyprland" ];
        "org.freedesktop.impl.portal.Screenshot" = [ "hyprland" ];
      };
    };
  };

  # Declarative Helium extensions: /etc/chromium/policies/managed (Helium reads it).
  # IDs were checked against the Chrome Web Store update endpoint.
  programs.chromium = {
    enable = true;
    extensions = [
      "mnjggcdmjocbbbhaepdhchncahnbgone" # SponsorBlock
      "gebbhagfogifgggkldgodflihgfeippi" # Return YouTube Dislike
      "dbepggeogbaibhgnhhndojpepiihcmeb" # Vimium
      "pkehgijcmpdhfbdbbnkijodmdjhbjlgp" # Privacy Badger (learns and blocks trackers)
      "ldpochfccmkkmhdbclfhpagapcfdljkj" # Decentraleyes (serves common CDN libraries locally)
      "mdjildafknihdffpkfmmpnpoiajfjnjd" # Consent-O-Matic (auto-declines cookie banners)
      "hhinaapppaileiechjoiifaancjggfjm" # Web Scrobbler (already installed)
      "padcfdpdlnpdojcihidkgjnmleeingep" # Bandcamp Enhancement Suite (already installed)
      "nngceckbapebfimnlniiiahkandclblb" # Bitwarden (already installed)
    ];
    # "Continue where you left off": 1 = restore last session. Chromium only keeps
    # session cookies (logins without an expiry) across quits when this is set;
    # otherwise they are dropped on every exit and you get logged out.
    extraOpts.RestoreOnStartup = 1;
  };

  environment.systemPackages =
    with pkgs;
    [
      git
      curl
      wget
      jq
      tree
      unzip
      zip
      neovim
      # Diagnostics / hardware
      htop
      btop
      lm_sensors
      usbutils
      gparted
      exfatprogs
      # gvfs's network:// backend (nemo "Network") spawns it to find SMB hosts
      wsdd
      # Pairs with services.usbmuxd
      libimobiledevice
      ifuse
      # Pairs with programs.coolercontrol
      coolercontrol.coolercontrol-gui
      kdePackages.ark
      kdePackages.qt6ct
    ]
    ++ lib.optionals (inputs.dvr-patched.packages ? ${pkgs.stdenv.hostPlatform.system}) [
      # dvr-patched fetches EdvinNilsson/ffmpeg_encoder_plugin at mutable rev "main",
      # so pin it explicitly.
      (inputs.dvr-patched.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
        fetchFromGitHub =
          args:
          pkgs.fetchFromGitHub (
            if (args.repo or "") == "ffmpeg_encoder_plugin" && (args.rev or "") == "main" then
              args
              // {
                rev = "a4e954594c41fcaf32f32be996c8f5b14f7eb557";
                hash = "sha256-ydIDdXargch69rUL6gLLxwPOysAtW7bsyCFyvL8Qvak=";
              }
            else
              args
          );
      })
    ];

  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      nerd-fonts.fira-code
      nerd-fonts.jetbrains-mono
      nerd-fonts.sauce-code-pro
      source-code-pro
      # picked for legibility; the quick picks in Themes → App style
      inter
      atkinson-hyperlegible-next
      atkinson-hyperlegible-mono
      lexend
      ibm-plex
      source-sans
      nerd-fonts.blex-mono
      nerd-fonts.commit-mono
      nerd-fonts.hack
      nerd-fonts.iosevka
      b612 # the lumon theme's mono (rise-theme-fonts only has B612)
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-cjk-serif
      noto-fonts-color-emoji
      font-awesome

      newcomputermodern
      libertinus
      stix-two
      lmodern
      dejavu_fonts
      liberation_ttf
    ];
    fontconfig.defaultFonts = {
      monospace = [ "FiraCode Nerd Font Mono" ];
      sansSerif = [ "Noto Sans" ];
      serif = [ "Noto Serif" ];
      emoji = [ "Noto Color Emoji" ];
    };
  };
}
