{
  config,
  lib,
  pkgs,
  username,
  ...
}:

{
  imports = [ ../common/desktop.nix ];

  boot.kernelModules = [ "nct6775" ];

  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  systemd.targets = {
    sleep.enable = false;
    suspend.enable = false;
    hibernate.enable = false;
    hybrid-sleep.enable = false;
  };

  # Secure Boot keys have been enrolled; see docs/secure-boot.md. The TPM
  # keyslot (enrolled separately with systemd-cryptenroll) is in ./disk.nix.
  dots.secureBoot.enable = true;

  # Host age key is backed up in pass at dots/age-nixos.
  dots.secrets = {
    enable = true;
    # Encrypted ciphertext only; the age key stays outside the repo and store.
    file = ../../secrets/nixos.yaml;
  };
  sops.secrets =
    let
      hasSecret =
        k:
        config.dots.secrets.enable
        && lib.hasInfix "\n${k}:" ("\n" + builtins.readFile config.dots.secrets.file);
      hasRcloneOAuth = hasSecret "rclone-gdrive-client-id" && hasSecret "rclone-gdrive-client-secret";
      # Optional secrets the user reads directly, declared once added to the file.
      userSecrets = lib.filter hasSecret [
        "mail-gmail-password"
        "mail-proton-password"
        "mail-custom-password"
        "aoc-session" # Advent of Code login cookie for ~/Ziad0dev/aoc2026's ./aoc fetch
        "lyber-api-key" # Lyber AI API key for pi (~/.pi/agent/models.json)
      ];
    in
    lib.mkIf config.dots.secrets.enable (
      {
        restic-password.path = "/etc/restic/password";
        soulseek-password.owner = username;
      }
      // lib.optionalAttrs hasRcloneOAuth {
        rclone-gdrive-client-id.owner = username;
        rclone-gdrive-client-secret.owner = username;
      }
      // lib.genAttrs userSecrets (_: {
        owner = username;
      })
    );

  dots.recording.monitor = "DP-1";
  dots.clearstem = {
    enable = true;
    preset = "oled";
  };
  dots.lanInterface = "enp5s0";
  # download bufferbloat (modules/sqm.nix): shaped here, since the gateway's
  # Smart Queues can't do a full gigabit
  dots.sqm = {
    enable = true;
    download = "900mbit";
  };

  # the swap partition is in ./disk.nix
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaPersistenced = true;
    package = pkgs.nvidia_cachyos-bore;
  };
  # Enable Page Attribute Table (PAT) for faster VRAM/PCIe memory mappings.
  boot.extraModprobeConfig = ''
    options nvidia NVreg_UsePageAttributeTable=1
  '';
  services.lact.enable = true;
  programs.coolercontrol.enable = true;
}
