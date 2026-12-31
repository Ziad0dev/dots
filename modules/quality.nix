{
  lib,
  pkgs,
  username,
  ...
}:

{

  options.dots.repoPath = lib.mkOption {
    type = lib.types.strMatching "/.*";
    default = "/home/${username}/dots";
    description = "Absolute path of the checked-out dots repo on this machine.";
  };

  config = {

    nix.daemonCPUSchedPolicy = "idle";
    nix.daemonIOSchedClass = "idle";

    security.sudo.execWheelOnly = true;

    nix.settings = {
      allowed-users = [ "@wheel" ];
      # no keep-outputs: with it (and keep-derivations, Nix's default) every
      # build-time input of every live generation stayed out of the GC's
      # reach. nix-direnv roots its own shells.
      substituters = [
        "https://ziad0dev-dots.cachix.org"
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        "ziad0dev-dots.cachix.org-1:gDAKCr6iVrI87u0Q11hEjzyEKnK/J7G65AtRKhG/oaw="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };

    boot.tmp.cleanOnBoot = true;

    boot.kernel.sysctl = {
      "vm.max_map_count" = 2147483642;
      "kernel.split_lock_mitigate" = 0;
      "net.core.rmem_max" = 8388608;
      # Sockets that don't size their own receive buffer get this one. The
      # 208 KiB kernel default overflowed in bursts (UdpRcvbufErrors): a call
      # app's video arrives as a burst of UDP packets per frame, and if its
      # network thread stalls a moment the rest are dropped, which shows as
      # glitching until the next keyframe. Discord's call sockets keep the
      # default.
      "net.core.rmem_default" = 4194304;
    };

    services.fstrim = {
      enable = true;
      interval = "weekly";
    };

    services.locate = {
      enable = true;
      package = pkgs.plocate;
      prunePaths = [
        "/tmp"
        "/var/tmp"
        "/var/cache"
        "/var/lib/docker"
        "/var/lib/libvirt"
        "/nix/store"
        "/mnt"
      ];
    };

    services.smartd = {
      enable = true;
      autodetect = true;
      notifications.wall.enable = true;
    };

    services.fwupd.enable = true;

    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = false;
    };

  };
}
