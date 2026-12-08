# Offline knowledge, maps and AI: everything here keeps working with no
# internet. Kiwix serves the library (Wikipedia, medicine, survival guides,
# repair manuals, books), a MapLibre page shows the Protomaps planet, Open
# WebUI talks to the local models and can search the library, and a weekly
# archive keeps this system rebuildable offline. One hub page links it all.
{
  config,
  lib,
  ...
}:

let
  cfg = config.zi.offline;
  inherit (lib) mkOption types;
  ident = types.strMatching "[A-Za-z0-9._-]+";
in
{
  imports = [
    ./options.nix
    ./hub.nix
    ./services.nix
    ./navigation.nix
  ];

  options.zi.offline = {
    enable = lib.mkEnableOption "offline knowledge, maps and AI for when the internet is gone";

    user = mkOption {
      type = types.strMatching "[a-z_][a-z0-9_-]*";
      description = "Owner of the downloaded data; the download and archive jobs run as this user.";
    };

    group = mkOption {
      type = types.strMatching "[a-z_][a-z0-9_-]*";
      default = "users";
      description = "Group of the downloaded data.";
    };

    hub.port = mkOption {
      type = types.port;
      default = 8090;
      description = "Port of the hub page (library, maps, CyberChef).";
    };

    meshtastic = {
      enable = mkOption {
        type = types.bool;
        default = cfg.comms.enable;
        defaultText = lib.literalExpression "config.zi.offline.comms.enable";
        description = "Serve the Meshtastic web client: message over a LoRa node from any browser, no internet.";
      };
      port = mkOption {
        type = types.port;
        default = 8094;
        description = "Port of the Meshtastic web client (it can't live under the hub's path).";
      };
    };

    lan.interfaces = mkOption {
      type = types.listOf ident;
      default = [ ];
      example = [
        "enp3s0"
        "tailscale0"
      ];
      description = "Interfaces other devices may reach the hub and the AI on. Empty: this machine only.";
    };

    desktop.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Install the desktop apps: the Kiwix reader and CoMaps (offline maps with search and routing; regions are downloaded in the app).";
    };

    comms.enable = lib.mkEnableOption "radio and mesh tools: JS8Call, Fldigi, WSJT-X, CHIRP, Direwolf, SDR++, Gqrx, rtl-sdr and the Meshtastic CLI";
  };
}
