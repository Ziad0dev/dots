{
  config,
  lib,
  pkgs,
  ...
}:
let
  gstPlugins = with pkgs.gst_all_1; [
    gstreamer
    gst-plugins-base
    gst-plugins-good
    gst-plugins-bad
    gst-plugins-ugly
    gst-libav
  ];

  sunbird = pkgs.writeShellApplication {
    name = "sunbird";
    text = ''
      bin="''${XDG_DATA_HOME:-$HOME/.local/share}/sunbird/sunbird"
      if [ ! -x "$bin" ]; then
        msg="Sunbird binary not found at $bin"
        printf '%s\n' "$msg" >&2
        if command -v notify-send >/dev/null 2>&1; then
          notify-send -a sunbird "Sunbird not installed" "$msg" || true
        fi
        exit 1
      fi
      export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      if [ -z "''${WAYLAND_DISPLAY:-}" ]; then
        for sock in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
          if [ -S "$sock" ]; then
            export WAYLAND_DISPLAY="''${sock##*/}"
            break
          fi
        done
      fi
      export GST_PLUGIN_SYSTEM_PATH_1_0="${lib.makeSearchPath "lib/gstreamer-1.0" (map lib.getLib gstPlugins)}''${GST_PLUGIN_SYSTEM_PATH_1_0:+:$GST_PLUGIN_SYSTEM_PATH_1_0}"
      if [ -d /sys/module/nvidia ]; then
        export LIBVA_DRIVER_NAME=nvidia
        export NVD_BACKEND=direct
        export LIBVA_DRIVERS_PATH=/run/opengl-driver/lib/dri
        # Expose libcuda / libnvidia-encode / libnvcuvid to foreign ELFs (discord-phoenix
        # and video-codec-probe) via NIX_LD_LIBRARY_PATH rather than LD_LIBRARY_PATH,
        # which breaks Wayland display connection under nix-ld.
        export NIX_LD_LIBRARY_PATH="/run/opengl-driver/lib''${NIX_LD_LIBRARY_PATH:+:$NIX_LD_LIBRARY_PATH}"
      fi
      exec "$bin" "$@"
    '';
  };

  # Alias `discord` -> `sunbird` so existing desktop entries, Hyprland binds,
  # and x-scheme-handler/discord route straight to Sunbird.
  discordCompat = pkgs.runCommand "discord-sunbird-compat" { } ''
    mkdir -p "$out/bin"
    ln -s "${sunbird}/bin/sunbird" "$out/bin/discord"
  '';
in
{
  home.packages = [
    sunbird
    discordCompat
  ];

  # Live theme symlink for Sunbird's `desktop-themes` plugin
  xdg.dataFile."discord-phoenix/sunbird/themes/dots.theme.css".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/vencord.css";
}
