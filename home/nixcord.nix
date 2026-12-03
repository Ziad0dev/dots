{
  config,
  lib,
  pkgs,
  options,
  ...
}:
let
  vencord = options.programs.nixcord.discord.vencord.package.default.overrideAttrs (o: {
    postPatch = (o.postPatch or "") + ''
      substituteInPlace src/plugins/voiceMessages/index.tsx \
        --replace-fail \
          'IS_DISCORD_DESKTOP ? VoiceRecorderDesktop : VoiceRecorderWeb' \
          'VoiceRecorderWeb'
    '';
  });

  discord = lib.makeOverridable (lib.mirrorFunctionArgs pkgs.discord.override (
    args:
    let
      stock = pkgs.discord.override (
        builtins.intersectAttrs (lib.functionArgs pkgs.discord.override) args
      );
      # Discord 1.0.171 dropped the legacy module loader nixpkgs relies on and
      # dies with "Cannot find module 'discord_desktop_core'". The new host only
      # loads local modules when build_info.json sets disableUpdater and
      # localModulesRoot. Drop once nixpkgs ships the fix:
      # https://github.com/NixOS/nixpkgs/issues/587050
      base = stock.override {
        unwrappedDiscord = stock.unwrappedDiscord.overrideAttrs (old: {
          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.jq ];
          postInstall = (old.postInstall or "") + ''
            for app in "$out"/opt/*/; do
              jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                "$app/resources/build_info.json" > build_info.json
              install -m444 build_info.json "$app/resources/build_info.json"
            done
          '';
        });
      };
    in
    pkgs.symlinkJoin {
      name = "${base.name}-vaapi";
      paths = [ base ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        # Expose NVIDIA VA-API to Discord's FHS env when the driver is loaded so
        # ElectronVideoDecoder can decode H.264 streams on the GPU (note: Apple
        # VideoToolbox streams remain affected by nvidia-vaapi-driver#455).
        for bin in "$out/bin/discord" "$out/bin/Discord"; do
          if [ -e "$bin" ]; then
            wrapProgram "$bin" \
              --run 'if [ -d /sys/module/nvidia ]; then export LIBVA_DRIVER_NAME=nvidia NVD_BACKEND=direct LIBVA_DRIVERS_PATH=/run/opengl-driver/lib/dri; fi'
          fi
        done
      '';
    }
  )) { };

in
{
  programs.nixcord = {
    enable = true;

    # hide the upsell: Nitro, Shop, Quests and the gift button (palette lives in dots.css)
    quickCss = ''
      li:has(a[href="/store"]),
      li:has(a[href="/shop"]),
      li:has(a[href="/quest-home"]),
      a[href="/store"],
      a[href="/shop"],
      a[href="/quest-home"],
      button[aria-label*="gift" i],
      [role="button"][aria-label*="gift" i] {
        display: none !important;
      }
    '';

    discord = {
      enable = true;
      package = discord;
      vencord = {
        enable = true;
        package = vencord;
      };
      openASAR.enable = false;
      commandLineArgs = [
        "--enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiVideoDecoder,VaapiIgnoreDriverChecks,VaapiOnNvidiaGPUs"
        "--disable-features=WaylandWpColorManagerV1,EnableDrDc"
        # NVIDIA + native Wayland made the window flash see-through then black
        # every few seconds, with GPU compositing (empty frames) and without it
        # (software frames). Through XWayland, which Hyprland syncs properly on
        # NVIDIA, it doesn't; this comes after the wrapper's
        # --ozone-platform=wayland, and the last one wins.
        "--ozone-platform=x11"
      ];
    };

    config = {
      # the current dots theme (themectl renders it). Linked below rather than
      # through nixcord's `themes`, which copies a snapshot at activation;
      # themectl touches the link so Vencord reloads it on a theme switch.
      enabledThemes = [ "dots.css" ];
      frameless = true;
      transparent = false;
      useQuickCss = true;
      plugins = {
        anonymiseFileNames.enable = true;
        clearUrls.enable = true;
        crashHandler.enable = true;
        customIdle.enable = true;
        disableDeepLinks.enable = true;
        fakeNitro.enable = true;
        fixImagesQuality.enable = true;
        fixYoutubeEmbeds.enable = false;
        gameActivityToggle.enable = true;
        messageLogger.enable = true;
        noMosaic.enable = true;
        noPendingCount.enable = true;
        noTrack.enable = true;
        permissionsViewer.enable = true;
        pictureInPicture.enable = true;
        quickReply.enable = true;
        reverseImageSearch.enable = true;
        settings.enable = true;
        silentTyping.enable = true;
        translate.enable = true;
        unsuppressEmbeds.enable = true;
        viewRaw.enable = true;
        volumeBooster.enable = true;
        youtubeAdblock.enable = false;
        disableCallIdle.enable = true;
        memberCount.enable = true;
        voiceChatDoubleClick.enable = true;
        voiceMessages.enable = true;
      };
    };
  };

  xdg.configFile."Vencord/themes/dots.css".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/vencord.css";
}
