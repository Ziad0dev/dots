{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dots.musicProd;
  profileLib = "${config.home.profileDirectory}/lib";

  # nixpkgs' wineasio 1.3.0 installs wineasio64.dll whose internal PE module
  # name is "wineasio.dll", so Wine 11 looks for x86_64-unix/wineasio.dll.so
  # and fails with status=c0000135 unless that symlink exists alongside it.
  wineasioFixed = pkgs.symlinkJoin {
    name = "wineasio-fixed";
    paths = [ pkgs.wineasio ];
    postBuild = ''
      ln -s wineasio64.dll.so "$out/lib/wine/x86_64-unix/wineasio.dll.so"
      ln -s wineasio64.dll "$out/lib/wine/x86_64-windows/wineasio.dll"
    '';
  };

  dotsDaw = pkgs.writeShellApplication {
    name = "dots-daw";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      pipewire.jack
      wineWow64Packages.stagingFull
      wineasioFixed
      winetricks
      yabridge
      yabridgectl
    ];
    runtimeEnv = {
      DOTS_DAW_WINEASIO_DIR = "${wineasioFixed}/lib/wine";
    };
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-daw "$@"'';
  };
in
{
  options.dots.musicProd = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install native Linux DAWs/plugins (REAPER, Bitwig Studio, Vital, Surge XT, LSP, Dragonfly, Cardinal) and tuned WineASIO/Yabridge tooling for FL Studio & Windows VSTs.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      # Native Linux DAWs (zero Wine overhead; modules/audio.nix already sets
      # up rtkit, threadirqs, @audio rtprio/memlock, and pw-jack)
      reaper
      bitwig-studio

      # Native Linux synths & studio effects (CLAP / VST3 / LV2)
      vital
      surge-xt
      lsp-plugins
      dragonfly-reverb
      cardinal

      # Fast Windows DAW & VST bridge (fsync + DXVK + WineASIO + Yabridge)
      wineWow64Packages.stagingFull
      winetricks
      wineasioFixed
      yabridge
      yabridgectl
      dotsDaw
    ];

    # Make Nix-installed native plugins and yabridge bridges discoverable by
    # REAPER and Bitwig Studio without manual path hunting.
    home.sessionVariables = {
      CLAP_PATH = "${config.home.homeDirectory}/.clap:${profileLib}/clap";
      LV2_PATH = "${config.home.homeDirectory}/.lv2:${profileLib}/lv2";
      VST3_PATH = "${config.home.homeDirectory}/.vst3:${profileLib}/vst3";
      VST_PATH = "${config.home.homeDirectory}/.vst:${profileLib}/vst";
    };

    xdg.desktopEntries = {
      fl-studio = {
        name = "FL Studio";
        genericName = "Digital Audio Workstation";
        comment = "FL Studio via Wine + WineASIO + DXVK";
        exec = "dots-daw launch fl";
        icon = "audio-x-generic";
        terminal = false;
        categories = [
          "AudioVideo"
          "Audio"
          "Music"
        ];
      };
    };
  };
}
