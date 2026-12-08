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

  # Run rsync's receiving side as the data owner so root only reads the model
  # stores and a symlinked destination cannot redirect root writes.
  archiveReceiver = pkgs.writeShellApplication {
    name = "offline-archive-receiver";
    runtimeInputs = [ pkgs.util-linux ];
    text = ''
      shift
      exec setpriv --reuid=${lib.escapeShellArg cfg.user} --regid=${lib.escapeShellArg cfg.group} --init-groups -- "$@"
    '';
  };
in
{
  config = mkIf cfg.enable (mkMerge [
    {
      environment.systemPackages = [
        h.offline.offline-sync
      ]
      ++ optionals cfg.desktop.enable [
        pkgs.kiwix
        pkgs.comaps
      ];

      # The desktop reader keeps its own library: by default it watches the
      # shelf of links, so every book appears in it (Qt reads this system-wide
      # file for any setting the user hasn't set in the app)
      environment.etc."xdg/kiwix-desktop/Kiwix-desktop.conf" =
        mkIf (cfg.desktop.enable && cfg.kiwix.enable)
          {
            text = ''
              [monitor]
              dir=${cfg.kiwix.shelf}
            '';
          };

      # the sync's settings, for running `offline-sync status` by hand
      environment.variables.OFFLINE_CONFIG = "${h.syncConfig}";

      systemd.services.offline-sync = {
        description = "Download new releases of the offline library and map";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        unitConfig.RequiresMountsFor = h.dataDirs;
        environment.OFFLINE_CONFIG = "${h.syncConfig}";
        # a switch must not restart (and then wait out) a download that runs
        # for hours; the new code takes over on the next run
        restartIfChanged = false;
        serviceConfig = h.userJob // {
          Type = "oneshot";
          User = cfg.user;
          Group = cfg.group;
          StateDirectory = "offline-sync";
          StateDirectoryMode = "0755";
          ProtectHome = true;
          # an empty library first, so kiwix-serve is up while the books arrive
          ExecStartPre = [
            "${h.offline.offline-sync}/bin/offline-sync prepare"
          ]
          ++ optional cfg.kiwix.enable "+${pkgs.systemd}/bin/systemctl start --no-block kiwix-serve.service";
          ExecStart = "${h.offline.offline-sync}/bin/offline-sync all";
          # the first run downloads hundreds of GB
          TimeoutStartSec = "infinity";
        };
      };

      systemd.timers.offline-sync = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = cfg.sync.onCalendar;
          Persistent = true;
          RandomizedDelaySec = "6h";
        };
      };
    }

    (mkIf cfg.kiwix.enable {
      services.kiwix-serve = {
        enable = true;
        address = "127.0.0.1";
        inherit (cfg.kiwix) port;
        libraryPath = h.library;
        extraArgs = [
          "--monitorLibrary"
          "--urlRootLocation"
          "/library"
        ];
      };
      # until the first sync writes library.xml there is nothing to serve;
      # the sync starts it then
      systemd.services.kiwix-serve.unitConfig = {
        RequiresMountsFor = h.kiwixDirs;
        ConditionPathExists = h.library;
      };
    })

    (mkIf cfg.ai.enable {
      services.ollama = {
        enable = lib.mkDefault true;
        loadModels = cfg.ai.models ++ [ cfg.ai.embeddingModel ];
      };

      services.open-webui = {
        enable = true;
        host = if cfg.lan.interfaces != [ ] then "0.0.0.0" else "127.0.0.1";
        inherit (cfg.ai) port;
        environment = {
          OLLAMA_BASE_URL = "http://127.0.0.1:${toString config.services.ollama.port}";
          ENABLE_OPENAI_API = if cfg.ai.openaiUrls != [ ] then "True" else "False";
          OPENAI_API_BASE_URLS = lib.concatStringsSep ";" cfg.ai.openaiUrls;
          OPENAI_API_KEYS = lib.concatStringsSep ";" (map (_: "none") cfg.ai.openaiUrls);
          # nothing is fetched from the internet: documents are embedded by Ollama
          OFFLINE_MODE = "True";
          RAG_EMBEDDING_ENGINE = "ollama";
          RAG_EMBEDDING_MODEL = cfg.ai.embeddingModel;
          ENABLE_WEB_SEARCH = "False";
          ANONYMIZED_TELEMETRY = "False";
          DO_NOT_TRACK = "True";
          SCARF_NO_ANALYTICS = "True";
          # seeded on first start; changes made in the admin panel then persist
          TOOL_SERVER_CONNECTIONS = builtins.toJSON (
            optional cfg.kiwix.enable {
              type = "openapi";
              url = "http://127.0.0.1:${toString cfg.ai.toolsPort}";
              path = "openapi.json";
              spec_type = "url";
              auth_type = "none";
              key = "";
              config = {
                enable = true;
                # every account may use it, not only the admin
                access_grants = [
                  {
                    principal_type = "user";
                    principal_id = "*";
                    permission = "read";
                  }
                ];
              };
              info = {
                id = "offline-library";
                name = "Offline library";
                description = "Search and read the offline library (Wikipedia, medicine, survival and repair guides, books).";
              };
            }
          );
        };
      };

      systemd.services.open-webui = {
        after = [ "ollama.service" ];
        wants = [ "ollama.service" ];
      };

      systemd.services.offline-library-tools = mkIf cfg.kiwix.enable {
        description = "Library tools for Open WebUI: search and read the Kiwix library";
        wantedBy = [ "multi-user.target" ];
        after = [ "kiwix-serve.service" ];
        unitConfig = {
          StartLimitIntervalSec = 300;
          StartLimitBurst = 5;
        };
        environment = {
          KIWIX_URL = "http://127.0.0.1:${toString cfg.kiwix.port}/library";
          HOST = "127.0.0.1";
          PORT = toString cfg.ai.toolsPort;
        };
        serviceConfig = h.sandbox // {
          ExecStart = "${h.offline.offline-library-tools}/bin/offline-library-tools";
          DynamicUser = true;
          ProtectHome = true;
          MemoryDenyWriteExecute = true;
          CapabilityBoundingSet = [ "" ];
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
          ];
          Restart = "on-failure";
          RestartSec = 5;
          Nice = 0;
        };
      };
    })

    (mkIf (cfg.archive.cacheDir != null || cfg.archive.models != { }) {
      systemd.services.offline-archive = {
        description = "Archive this system's Nix closure, flake inputs and models for offline use";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        unitConfig.RequiresMountsFor = h.archiveDirs;
        environment = {
          OFFLINE_CONFIG = "${h.syncConfig}";
          XDG_CACHE_HOME = "/var/cache/offline-archive";
        };
        # like offline-sync: a switch leaves a running archive alone
        restartIfChanged = false;
        path = [ config.nix.package ];
        serviceConfig = h.userJob // {
          Type = "oneshot";
          User = cfg.user;
          Group = cfg.group;
          CacheDirectory = "offline-archive";
          # reads the flake checkout
          ProtectHome = "read-only";
          ExecStart = [
            "${h.offline.offline-sync}/bin/offline-sync archive"
          ]
          # model stores belong to their services: root reads them, while the
          # receiver drops to the data owner before writing the destination
          ++ lib.mapAttrsToList (
            source: destination:
            "+${pkgs.rsync}/bin/rsync -a --delete --mkpath -e ${archiveReceiver}/bin/offline-archive-receiver --rsync-path=${pkgs.rsync}/bin/rsync ${h.systemdArg "${source}/"} ${h.systemdArg "archive:${destination}/"}"
          ) cfg.archive.models;
          TimeoutStartSec = "infinity";
        };
      };

      systemd.timers.offline-archive = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = cfg.archive.onCalendar;
          Persistent = true;
          RandomizedDelaySec = "2h";
        };
      };
    })
  ]);
}
