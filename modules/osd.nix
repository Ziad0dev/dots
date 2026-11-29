{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.swayosd ];
  services.dbus.packages = [ pkgs.swayosd ];
  systemd.packages = [ pkgs.swayosd ];
  systemd.services.swayosd-libinput-backend = {
    wantedBy = [ "graphical.target" ];
    serviceConfig = import ../lib/hardening.nix // {
      # reads /dev/input/event* via libinput and listens for udev events
      PrivateDevices = false;
      ProtectSystem = "strict";
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_NETLINK"
      ];
      IPAddressDeny = "any";
    };
  };
}
