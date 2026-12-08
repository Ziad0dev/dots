{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.zi.offline;
  h = import ./helpers.nix { inherit config lib pkgs; };
  inherit (lib)
    mkIf
    mkMerge
    optional
    optionals
    ;

  hubConfig = pkgs.writeTextDir "config.json" (
    builtins.toJSON {
      host = config.networking.hostName;
      library = cfg.kiwix.enable;
      maps = cfg.maps.enable;
      docs = cfg.docs.enable;
      apps = cfg.apps.enable;
      navigation = cfg.navigation.enable;
      aiPort = h.optVal cfg.ai.enable cfg.ai.port;
      meshtasticPort = h.optVal cfg.meshtastic.enable cfg.meshtastic.port;
      nixCache = cfg.archive.cacheDir;
      inherit (cfg.archive) flake bundle;
    }
  );

  caddyBind = lib.optionalString (cfg.lan.interfaces == [ ]) "bind 127.0.0.1";

  # what the user may start and stop without sudo
  units = [
    "offline-sync.service"
    "offline-archive.service"
    "kiwix-serve.service"
  ]
  ++ optionals cfg.ai.enable [
    "open-webui.service"
    "offline-library-tools.service"
  ]
  # the sync restarts these once it has rebuilt their data
  ++ optionals cfg.navigation.enable [
    "offline-routing.service"
    "offline-search.service"
  ];
in
{
  config = mkIf cfg.enable (mkMerge [
    {
      services.caddy = {
        enable = true;
        # plain `handle` blocks only: Caddy tries them longest path first and
        # the catch-all last (handle_path sorts apart from handle)
        virtualHosts."http://:${toString cfg.hub.port}".extraConfig = ''
          ${caddyBind}
          redir /cyberchef /cyberchef/
          ${lib.optionalString cfg.kiwix.enable ''
            handle /library* {
              reverse_proxy 127.0.0.1:${toString cfg.kiwix.port}
            }
          ''}
          ${lib.optionalString cfg.maps.enable ''
            redir /maps /maps/
            handle /maps/data/* {
              uri strip_prefix /maps/data
              root * ${builtins.toJSON cfg.maps.dir}
              file_server
            }
            handle /maps/* {
              uri strip_prefix /maps
              root * ${builtins.toJSON "${h.offline.offline-maps-viewer}"}
              file_server
            }
          ''}
          handle /cyberchef/* {
            uri strip_prefix /cyberchef
            root * ${builtins.toJSON "${pkgs.cyberchef}/share/cyberchef"}
            file_server
          }
          ${lib.optionalString cfg.docs.enable ''
            redir /docs /docs/
            handle /docs/* {
              uri strip_prefix /docs
              root * ${builtins.toJSON cfg.docs.dir}
              file_server browse
            }
          ''}
          ${lib.optionalString cfg.apps.enable ''
            redir /apps /apps/
            handle /apps/* {
              uri strip_prefix /apps
              root * ${builtins.toJSON cfg.apps.dir}
              # phones offer to install, rather than save, a file with this type
              header *.apk Content-Type application/vnd.android.package-archive
              file_server browse
            }
          ''}
          ${lib.optionalString cfg.navigation.enable ''
            handle /nav/route {
              rewrite * /route
              reverse_proxy 127.0.0.1:${toString cfg.navigation.routingPort}
            }
            handle /nav/search {
              rewrite * /api?{query}
              reverse_proxy 127.0.0.1:${toString cfg.navigation.searchPort}
            }
            handle /nav/reverse {
              rewrite * /reverse?{query}
              reverse_proxy 127.0.0.1:${toString cfg.navigation.searchPort}
            }
          ''}
          handle /status.json {
            root * ${builtins.toJSON h.stateDir}
            file_server
          }
          handle /config.json {
            root * ${builtins.toJSON "${hubConfig}"}
            file_server
          }
          handle {
            root * ${builtins.toJSON "${h.offline.offline-hub}"}
            file_server
          }
        '';
      };

      # By user, not session: terminals and desktop shells often run as
      # systemd user services, outside the login session, where polkit sees no
      # active session. The unit list is what keeps this narrow.
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          var units = ${builtins.toJSON units};
          if (action.id == "org.freedesktop.systemd1.manage-units"
              && subject.user == ${builtins.toJSON cfg.user}
              && units.indexOf(action.lookup("unit")) >= 0) {
            return polkit.Result.YES;
          }
        });
      '';
    }

    # The client loads from /, so it gets its own port. From another device
    # it can reach a node over Wi-Fi (HTTP); USB and Bluetooth need a secure
    # page, which over plain HTTP only this machine's own browser is.
    (mkIf cfg.meshtastic.enable {
      services.caddy.virtualHosts."http://:${toString cfg.meshtastic.port}".extraConfig = ''
        ${caddyBind}
        root * ${builtins.toJSON "${pkgs.meshtastic-web}"}
        try_files {path} /index.html
        file_server
      '';
    })

    (mkIf (cfg.lan.interfaces != [ ]) {
      networking.firewall.interfaces = lib.genAttrs cfg.lan.interfaces (_: {
        allowedTCPPorts = [
          cfg.hub.port
        ]
        ++ optional cfg.ai.enable cfg.ai.port
        ++ optional cfg.meshtastic.enable cfg.meshtastic.port;
      });
    })
  ]);
}
