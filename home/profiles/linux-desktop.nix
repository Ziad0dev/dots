{
  config,
  lib,
  pkgs,
  inputs,
  system,
  ...
}:

{
  # English only: drop translated man page trees from the user profile
  home.extraProfileCommands = ''
    find $out/share/man -mindepth 1 -maxdepth 1 ! -name 'man[0-9n]*' -exec rm -rf {} + 2>/dev/null || true
  '';

  imports = [
    ./linux-desktop-pkgs.nix
    ./linux-desktop-services.nix
    inputs.nixcord.homeModules.nixcord
    ../discord.nix
    inputs.spicetify-nix.homeManagerModules.default
    inputs.rex.homeManagerModules.default
    ../emacs.nix
    ../virt.nix
    ../documents.nix
    ../quickshell-rise
    ../easyeffects.nix
    ../theming.nix
    ../ai-usage.nix
    ../github-inbox.nix
    ../kvantum.nix
    ../theme-kits.nix
    ../obsidian
    ../cleanup.nix
    ../cloud-backup.nix
    ../email.nix
    ../soulseek
    ../upstream-watch.nix
    ../desktop-tools
    ../sway.nix
    ../phone.nix
    ../flatpak.nix
    ../superwhisper.nix
  ]
  ++ lib.optionals (system == "x86_64-linux") [
    ../spicetify.nix
    ../music-prod.nix
    ../reversing.nix
  ];

  dots.upstreamWatch.enable = true;
  # alongside voxtype (SUPER + V): Superwhisper holds Right Alt (x86_64-only release)
  services.superwhisper.enable = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;

  # Superlogical Rex CLI + personal user server (Linux desktop GUI not out yet)
  programs.rex.enable = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;
  services.rex.enable = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;

  # Lights up in the bar when a Superwhisper release is newer than the one
  # installed; update via `nix flake update superwhisper` (or weekly flake-update.yml).
  dots.upstreamWatch.watches.superwhisper = lib.mkIf config.services.superwhisper.enable {
    description = "Superwhisper update available";
    url = "https://github.com/superultrainc/superwhisper-linux-releases/releases";
    check = ''
      installed=${config.services.superwhisper.package.version}
      latest=$(curl -fsSL --proto '=https' --max-time 20 https://tux.superwhisper.com/stable.json | jq -er .version) || exit 2
      [[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected version in the manifest"; exit 2; }
      if [ "$latest" != "$installed" ] && [ "$(printf '%s\n' "$installed" "$latest" | sort -V | tail -1)" = "$latest" ]; then
        echo "Superwhisper $latest is out (installed $installed); run nix flake update superwhisper, then switch"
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

  # settings.ini is dots-appearance's too: it follows the theme (light/dark,
  # GTK theme, icons, cursor, font) where home-manager's is fixed
  xdg.configFile."gtk-3.0/settings.ini".enable = lib.mkForce false;
  xdg.configFile."gtk-4.0/settings.ini".enable = lib.mkForce false;
}
