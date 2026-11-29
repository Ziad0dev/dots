{ pkgs, ... }:

# Apps, remotes and overrides are declared per user in home/flatpak.nix
# (nix-flatpak). What's left here depends on the running driver.
{
  services.flatpak.enable = true;

  # Flatpak apps need the GL extension matching the loaded NVIDIA driver; its
  # name carries the version, so it is installed at runtime, not declared.
  systemd.user.services.flatpak-nvidia-gl = {
    description = "Install the flatpak GL extension for the loaded NVIDIA driver";
    wantedBy = [ "default.target" ];
    after = [ "flatpak-managed-install.service" ];
    restartIfChanged = false;
    unitConfig = {
      ConditionUser = "!@system";
      ConditionPathExists = "/sys/module/nvidia/version";
      StartLimitIntervalSec = 600;
      StartLimitBurst = 3;
    };
    path = [ pkgs.flatpak ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 30;
      Nice = 19;
      IOSchedulingClass = "idle";
    };
    script = ''
      nv=$(tr . - < /sys/module/nvidia/version)
      if flatpak info --user "org.freedesktop.Platform.GL.nvidia-$nv" >/dev/null 2>&1 \
        && flatpak info --user "org.freedesktop.Platform.GL32.nvidia-$nv" >/dev/null 2>&1; then
        exit 0
      fi
      flatpak install --user -y --noninteractive flathub \
        "org.freedesktop.Platform.GL.nvidia-$nv" \
        "org.freedesktop.Platform.GL32.nvidia-$nv"
    '';
  };
}
