{
  config,
  lib,
  pkgs,
  ...
}:
let
  phoenixPkg = config.programs.nixcord.finalPackage.phoenix;

  # Alias `discord` -> `discord-phoenix` so existing desktop entries, Hyprland
  # binds, and x-scheme-handler/discord route straight to Phoenix + Sunbird.
  discordCompat = pkgs.runCommand "discord-phoenix-compat" { } ''
    mkdir -p "$out/bin"
    ln -s "${phoenixPkg}/bin/discord-phoenix" "$out/bin/discord"
  '';

  sunbirdPlugins = [
    "anonymise-file-names"
    "clear-urls"
    "desktop-themes"
    "disable-call-idle"
    "fakenitro"
    "game-activity-toggle"
    "gif-names"
    "gif-provider-switcher"
    "member-count"
    "message-logger"
    "no-ads"
    "no-pending-count"
    "no-telemetry"
    "permissions-viewer"
    "reverse-image-search"
    "silent-typing"
    "translate"
    "unsuppress-embeds"
  ];
in
{
  programs.nixcord = {
    enable = true;
    discord = {
      electron.enable = false;
      phoenix = {
        enable = true;
        clientMod = "sunbird";
      };
    };
    config.plugins.sunbird =
      lib.genAttrs sunbirdPlugins (_: {
        enable = true;
      })
      // {
        desktop-themes = {
          enable = true;
          theme = "file:dots.theme.css";
        };
      };
  };

  home.packages = [ discordCompat ];

  # Live theme symlink for Sunbird's `desktop-themes` plugin
  xdg.dataFile."discord-phoenix/sunbird/themes/dots.theme.css".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/vencord.css";
}
