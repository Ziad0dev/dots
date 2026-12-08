{
  pkgs,
  ...
}:
{
  imports = [
    ./wrappers.nix
    ./services.nix
  ];

  home.packages = with pkgs; [
    wtype
    iw # the network pill's SSID probe
    cava
    pulseaudio
    wireplumber
    nvtop
    material-symbols
    google-sans-flex # dashboard text (Caelestia-style)
    rubik # dashboard clock
    nerd-fonts.jetbrains-mono
    # rise/ext: icon fonts and the desktop/lock themes' type
    material-design-icons
    material-icons
    nerd-fonts.iosevka
    nerd-fonts.symbols-only
    adwaita-fonts
    noto-fonts
    rise-theme-fonts
  ];

  programs.quickshell = {
    enable = true;
    package = pkgs.quickshell;
    activeConfig = "rise";
    systemd = {
      enable = true;
      target = "hyprland-session.target";
    };
  };
}
