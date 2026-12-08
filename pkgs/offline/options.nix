{
  config,
  lib,
  ...
}:

let
  cfg = config.zi.offline;
  catalog = import ./catalog.nix;
  inherit (lib) mkOption types;

  absPath = types.strMatching "/.*";
  httpUrl = types.strMatching "https?://.*";
  nonEmpty = types.strMatching "[^[:space:]].*";
  setList = lib.concatStringsSep ", " (
    lib.mapAttrsToList (name: set: "`${name}` (${set.size})") catalog.kiwix
  );
in
{
  options.zi.offline = {
    sync = {
      onCalendar = mkOption {
        type = nonEmpty;
        default = "monthly";
        description = "When to look for new releases of the library and the map (systemd OnCalendar).";
      };
      downloadLimit = mkOption {
        type = types.strMatching "0|[0-9]+[KMGkmg]?";
        default = "0";
        example = "20M";
        description = "Overall download speed cap in bytes per second (aria2 syntax); 0 means none.";
      };
    };

    kiwix = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Download and serve the Kiwix library.";
      };
      dir = mkOption {
        type = absPath;
        example = "/srv/offline/kiwix";
        description = "Where ZIM files and library.xml are kept.";
      };
      sets = mkOption {
        type = types.listOf (types.enum (lib.attrNames catalog.kiwix));
        default = [
          "survival"
          "medical"
          "encyclopedia"
          "practical"
        ];
        description = "Sets from catalog.nix to keep: ${setList}.";
      };
      setDirs = mkOption {
        type = types.attrsOf absPath;
        default = { };
        example = {
          books-all = "/mnt/big/kiwix";
        };
        description = "Keep these sets on another drive instead of `dir`.";
      };
      extraBooks = mkOption {
        type = types.listOf (types.strMatching "[A-Za-z0-9._-]+");
        default = [ ];
        example = [ "wikipedia_de_all_maxi" ];
        description = "More Kiwix catalog ids (`<name>` or `<name>_<flavour>`), kept in `dir`.";
      };
      shelf = mkOption {
        type = absPath;
        default = "${cfg.kiwix.dir}/all-books";
        defaultText = lib.literalExpression ''"''${config.zi.offline.kiwix.dir}/all-books"'';
        description = "A directory of links to every finished book, whichever drive it is on: the Kiwix desktop app's monitor directory (it can watch only one).";
      };
      port = mkOption {
        type = types.port;
        default = 8092;
        description = "kiwix-serve's port on 127.0.0.1; the hub serves it at /library.";
      };
    };

    maps = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Download the Protomaps planet basemap and serve it at /maps.";
      };
      dir = mkOption {
        type = absPath;
        description = "Where the planet map (planet.pmtiles) is kept.";
      };
      refreshDays = mkOption {
        type = types.ints.positive;
        default = 90;
        description = "Download a newer planet only once the copy is this many days behind the newest build.";
      };
    };

    ai = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Open WebUI on the local models, with the library as a tool.";
      };
      port = mkOption {
        type = types.port;
        default = 8091;
        description = "Open WebUI's port.";
      };
      models = mkOption {
        type = types.listOf (types.strMatching "[A-Za-z0-9._:/-]+");
        default = [
          "qwen3.6:35b-a3b"
          "gpt-oss:20b"
          # reads photos: labels, plants, injuries (attach an image in a chat)
          "qwen3-vl:8b"
        ];
        description = "Ollama models to keep pulled for offline use.";
      };
      embeddingModel = mkOption {
        type = types.strMatching "[A-Za-z0-9._:/-]+";
        default = "bge-m3";
        description = "Ollama embedding model Open WebUI uses for uploaded documents (multilingual).";
      };
      openaiUrls = mkOption {
        type = types.listOf httpUrl;
        default = [ ];
        example = [ "http://127.0.0.1:8080/v1" ];
        description = "OpenAI-compatible endpoints (llama.cpp servers) Open WebUI offers as well.";
      };
      toolsPort = mkOption {
        type = types.port;
        default = 8093;
        description = "Port of the library tool server on 127.0.0.1.";
      };
    };

    docs = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Keep the documents in catalog.nix (the national crisis brochure, Where There Is No Doctor) and serve them at /docs.";
      };
      dir = mkOption {
        type = absPath;
        default = "${dirOf cfg.kiwix.dir}/docs";
        defaultText = lib.literalExpression ''"''${dirOf config.zi.offline.kiwix.dir}/docs"'';
        description = "Where the documents are kept.";
      };
      extra = mkOption {
        type = types.attrsOf httpUrl;
        default = { };
        example = {
          "Local/Evacuation map.pdf" = "https://example.org/evacuation.pdf";
        };
        description = "More documents to keep, as path = URL.";
      };
    };

    apps = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Keep Android apps (APKs) and serve them at /apps, so a phone can install them with no internet.";
      };
      dir = mkOption {
        type = absPath;
        default = "${dirOf cfg.kiwix.dir}/apps";
        defaultText = lib.literalExpression ''"''${dirOf config.zi.offline.kiwix.dir}/apps"'';
        description = "Where the APKs are kept.";
      };
      abi = mkOption {
        type = types.enum [
          "arm64-v8a"
          "armeabi-v7a"
          "x86_64"
          "x86"
        ];
        default = "arm64-v8a";
        description = "The phones' CPU type: picks the build of apps that F-Droid builds per CPU.";
      };
      fdroid = mkOption {
        type = types.listOf (types.strMatching "[A-Za-z0-9._-]+");
        default = catalog.apps.fdroid;
        description = "F-Droid package ids to keep (newest build, checked against F-Droid's index).";
      };
      direct = mkOption {
        type = types.attrsOf httpUrl;
        default = catalog.apps.direct;
        description = "Other APKs, as file name = URL.";
      };
    };

    navigation = {
      enable = lib.mkEnableOption "place search and directions on the hub's map (Photon and Valhalla, from OpenStreetMap)";
      regions = mkOption {
        type = types.listOf (types.strMatching "[a-z0-9-]+(/[a-z0-9-]+)+");
        default = [ "europe/sweden" ];
        example = [
          "europe/sweden"
          "europe/norway"
        ];
        description = "Geofabrik regions (`continent/country`) to search and route in: about 1 GB of downloads and a few GB on disk per country.";
      };
      dir = mkOption {
        type = absPath;
        default = "${dirOf cfg.kiwix.dir}/navigation";
        defaultText = lib.literalExpression ''"''${dirOf config.zi.offline.kiwix.dir}/navigation"'';
        description = "Where the OpenStreetMap extracts, the routing tiles and the place index are kept.";
      };
      languages = mkOption {
        type = types.listOf (types.strMatching "[a-z]{2,3}");
        default = [
          "en"
          "sv"
        ];
        description = "Languages place names can be searched in, besides the local names.";
      };
      routingPort = mkOption {
        type = types.port;
        default = 8002;
        description = "Valhalla's port on 127.0.0.1; the hub serves it at /nav/route.";
      };
      searchPort = mkOption {
        type = types.port;
        default = 2322;
        description = "Photon's port on 127.0.0.1; the hub serves it at /nav/search and /nav/reverse.";
      };
    };

    archive = {
      cacheDir = mkOption {
        type = types.nullOr absPath;
        default = null;
        description = "Offline Nix binary cache of this system and its flake's inputs, so it can be rebuilt or reinstalled with no internet.";
      };
      flake = mkOption {
        type = types.nullOr absPath;
        default = null;
        description = "Checkout of this system's flake: its inputs go into the cache.";
      };
      bundle = mkOption {
        type = types.nullOr absPath;
        default = null;
        description = "Where to keep a git bundle (all history, one file) of `flake`.";
      };
      models = mkOption {
        type = types.attrsOf absPath;
        default = { };
        example = {
          "/var/lib/ollama/models" = "/mnt/archive/models/ollama";
        };
        description = "Model directories to mirror onto the archive drive, as source = destination.";
      };
      onCalendar = mkOption {
        type = nonEmpty;
        default = "weekly";
        description = "When to refresh the archive (systemd OnCalendar).";
      };
    };
  };
}
