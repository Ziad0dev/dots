{ config, ... }:
{
  # themectl itself is in home/themectl.nix (every profile)
  xdg.configFile."cava/config".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/cava";

  xdg.configFile."fuzzel/fuzzel.ini".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/fuzzel.ini";

  xdg.configFile."foot/foot.ini".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/foot.ini";

  # OBS: a Yami variant, picked once in Settings > Appearance (Style: Dots)
  xdg.configFile."obs-studio/themes/Dots.ovt".source =
    config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/theme/obs.ovt";
}
