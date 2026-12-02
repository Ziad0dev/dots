{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let

  # ProtectSystem = "full" (from lib/hardening.nix) already leaves /mnt/media
  # writable without adding a ReadWritePaths entry that would fail with
  # 226/NAMESPACE if the nofail automount is absent.
  hardening = import ../lib/hardening.nix;

  mediaRoot = "/mnt/media";

  mediaGid = 3000;

  # a oneshot running `tailscale <verb>` for the bar's Tailscale panel
  tailscaleUnit = verb: {
    description = "Tailscale ${verb} (bar panel)";
    after = [ "tailscaled.service" ];
    requires = [ "tailscaled.service" ];
    serviceConfig = import ../lib/hardening.nix // {
      Type = "oneshot";
      ExecStart = "${config.services.tailscale.package}/bin/tailscale ${verb}";
      # a logged-out node would wait for a login URL
      TimeoutStartSec = "30s";
      ProtectSystem = "strict";
      # only tailscaled's unix socket
      RestrictAddressFamilies = [ "AF_UNIX" ];
      IPAddressDeny = "any";
    };
  };

  extraNvidiaDevices = [
    "/dev/nvidia0"
    "/dev/nvidia-uvm"
    "/dev/nvidia-uvm-tools"
    "/dev/nvidia-modeset"
  ];
in
{

  services.jellyfin = {
    enable = true;

    openFirewall = false;

    hardwareAcceleration = {
      enable = true;
      type = "nvenc";

      device = "/dev/nvidiactl";
    };

    forceEncodingConfig = true;

    transcoding = {
      enableHardwareEncoding = true;

      hardwareEncodingCodecs = {
        hevc = true;
        av1 = false;
      };

      hardwareDecodingCodecs = {
        h264 = true;
        hevc = true;
        hevc10bit = true;
        vp8 = true;
        vp9 = true;
        av1 = true;
        mpeg2 = true;
        vc1 = true;

      };

      enableToneMapping = true;

      throttleTranscoding = true;

      h264Crf = 21;
      h265Crf = 26;
    };
  };
  services.plex = {
    enable = true;

    # LAN interface only, same as Jellyfin (see modules/lan.nix)
    openFirewall = false;

    # runs as the default `plex` user, but in the media group so it can
    # read/write under dmask=0002; dataDir stays on the system disk
    group = "media";

    # NVENC transcode devices, mirroring Jellyfin's DeviceAllow above
    accelerationDevices = [
      "/dev/nvidiactl"
      "/dev/nvidia0"
      "/dev/nvidia-uvm"
      "/dev/nvidia-uvm-tools"
      "/dev/nvidia-modeset"
    ];
  };

  systemd.services.plex = {
    unitConfig.RequiresMountsFor = [ mediaRoot ];
    # The server itself exits at once on stop, but its "Plex Script Host"
    # child ignores SIGTERM, so every shutdown sat out the default 90 s before
    # the SIGKILL. The database is closed by then; don't wait that long.
    serviceConfig.TimeoutStopSec = 15;
  };

  systemd.services.jellyfin.serviceConfig.DeviceAllow = map (d: "${d} rw") extraNvidiaDevices;

  fileSystems.${mediaRoot} = {
    device = "/dev/disk/by-uuid/2A0B-58D1";
    fsType = "exfat";
    noCheck = true;
    options = [

      "uid=${toString config.users.users.${username}.uid}"
      "gid=${toString mediaGid}"
      "dmask=0002"
      "fmask=0113"
      "iocharset=utf8"
      "nofail"
      "noatime"
      "x-gvfs-show"
      "x-systemd.automount"
    ];
  };

  systemd.services.jellyfin.unitConfig.RequiresMountsFor = [ mediaRoot ];

  users.groups.media.gid = mediaGid;

  services.radarr = {
    enable = true;
    group = "media";
    openFirewall = false;
    # Prowlarr runs in the wg namespace and reaches the host over its bridge.
    # The host firewall (modules/vpn.nix) limits access to that namespace only.
    settings.server.bindaddress = "0.0.0.0";
  };

  systemd.services.radarr.unitConfig.RequiresMountsFor = [ mediaRoot ];
  systemd.services.radarr.serviceConfig = hardening;

  services.sonarr = {
    enable = true;
    group = "media";
    openFirewall = false;
    # Prowlarr runs in the wg namespace and reaches the host over its bridge.
    # The host firewall (modules/vpn.nix) limits access to that namespace only.
    settings.server.bindaddress = "0.0.0.0";
  };

  systemd.services.sonarr.unitConfig.RequiresMountsFor = [ mediaRoot ];
  systemd.services.sonarr.serviceConfig = hardening;

  # Seerr (formerly Jellyseerr/Overseerr): mobile-friendly media request UI
  # connected to Jellyfin/Plex, Radarr and Sonarr. Admitted on LAN and tailnet
  # only (never globally).
  services.seerr = {
    enable = true;
    port = 5055;
    openFirewall = false;
    stateRevision = 1;
  };

  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  # The bar's Tailscale panel connects and disconnects by starting these two
  # units. Making the user the Tailscale operator instead would also let any
  # user process run `tailscale serve`/`funnel` and publish local services.
  systemd.services.tailscale-connect = tailscaleUnit "up";
  systemd.services.tailscale-disconnect = tailscaleUnit "down";

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      var units = ["tailscale-connect.service", "tailscale-disconnect.service"];
      if (action.id == "org.freedesktop.systemd1.manage-units"
          && subject.user == "${username}"
          && action.lookup("verb") == "start"
          && units.indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';

  # 5055: Seerr (Jellyseerr/Overseerr) media requests from phone/tailnet
  # 8443: Jellyfin over HTTPS via `tailscale serve --https 8443` (set by hand)
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    5055
    8096
    8443
    8920
  ];

  environment.systemPackages = with pkgs; [
    jellyfin-ffmpeg
  ];

}
