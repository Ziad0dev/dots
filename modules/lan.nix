{ config, lib, ... }:
{
  # the wired NIC, named by the host: it's hardware, and the LAN-facing
  # ports open on it only
  options.dots.lanInterface = lib.mkOption {
    type = lib.types.strMatching "[A-Za-z0-9._-]+";
    example = "enp5s0";
    description = "Network interface the LAN-facing services open their firewall ports on.";
  };

  config.networking.firewall.interfaces.${config.dots.lanInterface} = {
    allowedTCPPorts = [
      # Seerr (Jellyseerr/Overseerr) media request UI (modules/media.nix)
      5055
      8096
      8920
      # soulseek-rs (home/soulseek.nix) still listens on 2234 but isn't opened:
      # the WAN is behind CGNAT, so no port forward can reach it, and peers
      # connect out-and-back instead.
      32400
      # LocalSend (home/desktop-tools.nix): transfers
      53317
    ];
    allowedUDPPorts = [
      5353
      32410
      # LocalSend: discovery (multicast announcements)
      53317
    ];
  };
}
