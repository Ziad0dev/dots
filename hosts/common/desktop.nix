# Shared desktop base imported by hosts/nixos and every machine scaffolded by
# dots-install, keeping new machines 1-to-1 with dots as the repo evolves.
{
  lib,
  pkgs,
  inputs,
  username,
  hostname,
  ...
}:

{
  imports = [ ../nixos/packages.nix ];

  boot.loader.systemd-boot = {
    enable = lib.mkDefault true;
    configurationLimit = lib.mkDefault 3;
    editor = lib.mkDefault false;
  };
  boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
  boot.loader.timeout = lib.mkDefault 1;

  dots.secureBoot.enable = lib.mkDefault false;
  dots.greeter.theme = lib.mkDefault "demon";
  # a click per key press (modules/keysounds.nix); joins the group at next login
  dots.keysounds.enable = lib.mkDefault true;

  networking.hostName = hostname;
  networking.networkmanager.enable = true;

  time.timeZone = lib.mkDefault "Europe/Stockholm";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # English only: only these glibc locales are generated, and the translated
  # man page trees (man/de, man/ja, ...) are dropped from the system profile
  i18n.supportedLocales = [
    "C.UTF-8/UTF-8"
    "en_US.UTF-8/UTF-8"
  ];
  environment.extraSetup = ''
    find $out/share/man -mindepth 1 -maxdepth 1 ! -name 'man[0-9n]*' -exec rm -rf {} + 2>/dev/null || true
  '';

  services.xserver.xkb.layout = lib.mkDefault "us";

  zramSwap = {
    enable = true;
    memoryPercent = 150;
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;
  };

  services.dbus.enable = true;
  security.polkit.enable = true;

  security.polkit.extraConfig = ''
    // a fixed action list and the one user; not subject.active, which is
    // false outside a login session (SSH, a user service), as AGENTS.md says
    polkit.addRule(function(action, subject) {
      if (subject.user == "${username}" &&
          (action.id == "org.freedesktop.udisks2.filesystem-mount" ||
           action.id == "org.freedesktop.udisks2.filesystem-unmount-others" ||
           action.id == "org.freedesktop.udisks2.eject-media" ||
           action.id == "org.freedesktop.udisks2.power-off-drive")) {
        return polkit.Result.YES;
      }
    });
  '';
  services.printing.enable = true;
  services.printing.browsed.enable = false;
  services.gvfs.enable = true;
  services.udisks2.enable = true;

  services.usbmuxd.enable = true;

  hardware.bluetooth = {
    enable = lib.mkDefault false;
    powerOnBoot = lib.mkDefault false;
  };
  services.blueman.enable = lib.mkDefault false;
  # the bar's battery widget asks UPower; without it Quickshell logs a warning
  # on every start (and a UPS or Bluetooth battery would show up here)
  services.upower.enable = true;

  # rootless only (started on first use by the `docker` fish function); the
  # root daemon and /run/docker.sock were never used
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
  };

  systemd.user.services.docker.wantedBy = lib.mkForce [ ];

  virtualisation.podman.enable = true;

  # Root has no password; normal administration uses sudo from the wheel group.
  # Use a NixOS live ISO to recover a machine that will not boot.
  users.users.root.hashedPassword = "!";

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    uid = 1000;
    extraGroups = [
      "wheel"
      "networkmanager"
      "audio"
      "video"
    ];
    shell = pkgs.fish;
  };
  programs.fish.enable = true;

  programs.agents.enable = lib.mkDefault true;
  programs.agents.pi.enable = lib.mkDefault true;
  programs.agents.antigravity.enable = lib.mkDefault pkgs.stdenv.hostPlatform.isx86_64;

  nixpkgs.overlays = import ../../lib/overlays.nix { inherit inputs; };
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.problems.handlers = {
    "gtk+".broken = "ignore";
  };

  nix = {
    optimise.automatic = true;
    # Run local Nix builds at idle CPU/IO priority and cap parallelism so
    # updates never starve the desktop or cause parallel-load test timeouts.
    daemonCPUSchedPolicy = "idle";
    daemonIOSchedClass = "idle";
    registry.chaotic.flake = inputs.chaotic;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      max-jobs = lib.mkDefault 2;
      cores = lib.mkDefault 4;
      # cache.nixos.org and its key are NixOS defaults (added after these);
      # listing them here too gave Nix two substituters for the one cache
      substituters = [
        "https://nix-community.cachix.org"
        "https://hyprland.cachix.org"
      ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
      ];
    };
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    MOZ_ENABLE_WAYLAND = "1";
    QT_QPA_PLATFORM = "wayland;xcb";
    QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
    _JAVA_AWT_WM_NONREPARENTING = "1";
  };

  programs.git.enable = true;
  programs.dconf.enable = true;

  home-manager.users.${username} =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      home.activation.createUserDataDirectories = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD mkdir -p "$HOME/Pictures"
        [ -d /mnt/media/wallpapers ] && [ ! -L "$HOME/Pictures/wallpapers" ] && $DRY_RUN_CMD rmdir "$HOME/Pictures/wallpapers" 2>/dev/null || true
        [ -d /mnt/media/wallpapers ] && [ ! -e "$HOME/Pictures/wallpapers" ] && [ ! -L "$HOME/Pictures/wallpapers" ] && $DRY_RUN_CMD ln -s /mnt/media/wallpapers "$HOME/Pictures/wallpapers" || true
        [ -e "$HOME/Pictures/wallpapers" ] || [ -L "$HOME/Pictures/wallpapers" ] || $DRY_RUN_CMD mkdir -p "$HOME/Pictures/wallpapers"
      '';

      # Kept out of this public repo (AGENTS.md), in ~/.config/dots-local/:
      #   pam-gnupg       keygrips pam-gnupg unlocks at login (modules/secrets.nix):
      #                   the key behind ~/.password-store; derived from its
      #                   .gpg-id on activation when the file is missing
      #   udiskie-ignore  filesystem UUIDs udiskie leaves alone, one per line
      xdg.configFile."pam-gnupg".source =
        config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/dots-local/pam-gnupg";
      xdg.configFile."udiskie/config.yml".source = lib.mkForce (
        config.lib.file.mkOutOfStoreSymlink "${config.xdg.stateHome}/dots/udiskie.yml"
      );
      home.activation.dotsLocalPrivate = lib.hm.dag.entryAfter [ "writeBoundary" ] (
        let
          base = builtins.toJSON {
            program_options = {
              inherit (config.services.udiskie) automount notify tray;
            };
          };
        in
        ''
          if [[ ! -v DRY_RUN ]]; then
            local_dir=${lib.escapeShellArg "${config.xdg.configHome}/dots-local"}
            state_dir=${lib.escapeShellArg "${config.xdg.stateHome}/dots"}
            mkdir -p "$local_dir" "$state_dir"
            if [ ! -s "$local_dir/pam-gnupg" ] && [ -s "$HOME/.password-store/.gpg-id" ]; then
              id=$(head -n1 "$HOME/.password-store/.gpg-id")
              (umask 077; ${pkgs.gnupg}/bin/gpg --batch --with-colons --with-keygrip -K -- "$id" 2>/dev/null \
                | ${pkgs.gawk}/bin/awk -F: '$1 == "grp" { print $10 }' >"$local_dir/pam-gnupg.tmp") || true
              if [ -s "$local_dir/pam-gnupg.tmp" ]; then mv -f "$local_dir/pam-gnupg.tmp" "$local_dir/pam-gnupg"; else rm -f "$local_dir/pam-gnupg.tmp"; fi
            fi
            ign="$local_dir/udiskie-ignore"
            [ -f "$ign" ] || ign=/dev/null
            # JSON is YAML; only UUID-shaped lines are taken
            ${lib.getExe pkgs.jq} -n --argjson base ${lib.escapeShellArg base} --rawfile ign "$ign" \
              '$base + { device_config: ($ign | split("\n") | map(select(test("^[0-9A-Fa-f-]{4,36}$")) | { id_uuid: ., ignore: true })) }' \
              >"$state_dir/udiskie.yml.tmp" && mv -f "$state_dir/udiskie.yml.tmp" "$state_dir/udiskie.yml"
          fi
        ''
      );
    };

  system.stateVersion = lib.mkDefault "24.05";
}
