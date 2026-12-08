{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.zi.offline;
  h = import ./helpers.nix { inherit config lib pkgs; };
  inherit (lib) mkIf mkMerge;
in
{
  config = mkIf cfg.enable (mkMerge [
    (mkIf cfg.comms.enable {
      environment.systemPackages = with pkgs; [
        js8call
        fldigi
        wsjtx
        chirp
        direwolf
        sdrpp
        gqrx
        rtl-sdr
        meshtastic
      ];
      # udev rules for RTL-SDR dongles; plugdev for those, dialout for
      # serial radios and Meshtastic nodes over USB
      hardware.rtl-sdr.enable = true;
      users.users.${cfg.user}.extraGroups = [
        "plugdev"
        "dialout"
      ];
    })

    # Directions and place search for the map. offline-sync downloads the
    # OpenStreetMap data and builds both databases, then restarts these; until
    # the first build they have nothing to serve and don't start.
    (mkIf cfg.navigation.enable (
      let
        server = {
          after = [ "network.target" ];
          wantedBy = [ "multi-user.target" ];
          unitConfig = {
            StartLimitIntervalSec = 300;
            StartLimitBurst = 5;
          };
          serviceConfig = h.userJob // {
            User = cfg.user;
            Group = cfg.group;
            ProtectHome = true;
            ProtectProc = "invisible";
            CapabilityBoundingSet = [ "" ];
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
            ];
            Restart = "on-failure";
            RestartSec = 10;
            # they answer people, unlike the background jobs
            Nice = 0;
            IOSchedulingClass = "best-effort";
          };
        };
      in
      {
        systemd.services.offline-routing = lib.recursiveUpdate server {
          description = "Offline directions (Valhalla) for the hub's map";
          unitConfig = {
            RequiresMountsFor = [ cfg.navigation.dir ];
            ConditionPathExists = "${cfg.navigation.dir}/valhalla/valhalla.json";
          };
          serviceConfig = {
            # libzmq's ip_resolver calls getifaddrs() over AF_NETLINK at startup
            RestrictAddressFamilies = server.serviceConfig.RestrictAddressFamilies ++ [
              "AF_NETLINK"
            ];
            ExecStart = "${h.offline.valhalla}/bin/valhalla_service ${h.systemdArg "${cfg.navigation.dir}/valhalla/valhalla.json"} 2";
          };
        };

        systemd.services.offline-search = lib.recursiveUpdate server {
          description = "Offline place search (Photon) for the hub's map";
          unitConfig = {
            RequiresMountsFor = [ cfg.navigation.dir ];
            ConditionPathExists = "${cfg.navigation.dir}/photon/photon_data";
          };
          environment.JAVA_OPTS = "-Xmx1g";
          serviceConfig.ExecStart = lib.concatStringsSep " " [
            "${h.offline.offline-photon}/bin/offline-photon serve"
            "-data-dir ${h.systemdArg "${cfg.navigation.dir}/photon"}"
            "-listen-ip 127.0.0.1"
            "-listen-port ${toString cfg.navigation.searchPort}"
          ];
        };
      }
    ))
  ]);
}
