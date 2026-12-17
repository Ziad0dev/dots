{
  config,
  lib,
  pkgs,
  ...
}:

let
  mediaRoot = "/mnt/media";
  helpers = import ../lib/subtitles.nix { inherit lib pkgs; };
  dotsBazarr = import ../lib/bazarr-cli.nix { inherit pkgs; };

  # Sources with a free account or API key turn on once their keys are in the
  # sops file. sops keeps key names in clear text; declaring a secret whose
  # key is missing would make sops-nix fail every secret, so check first.
  hasSecret =
    k:
    config.dots.secrets.enable
    && lib.hasInfix "\n${k}:" ("\n" + builtins.readFile config.dots.secrets.file);
  osSecrets = [
    "opensubtitles-username"
    "opensubtitles-password"
  ];
  hasOpenSubtitles = lib.all hasSecret osSecrets;
  # subdl.com and subsource.net: free API keys, each with its own daily limit
  hasSubdl = hasSecret "subdl-api-key";
  hasSubsource = hasSecret "subsource-api-key";
  # the web UI login: the MD5 of the password, which is what Bazarr stores
  # and compares against (an MD5 is quick to crack, so it stays in sops)
  hasUiLogin = hasSecret "bazarr-ui-password";
  secretNames =
    lib.optionals hasOpenSubtitles osSecrets
    ++ lib.optional hasSubdl "subdl-api-key"
    ++ lib.optional hasSubsource "subsource-api-key"
    ++ lib.optional hasUiLogin "bazarr-ui-password";

  # Sources that need no account: gestdown covers TV, yifysubtitles films,
  # bsplayer, subtitlecat and subf2m both. (tvsubtitles is left out: its
  # search page has returned 404 since the site changed.)
  providers = [
    "gestdown"
    "yifysubtitles"
    "bsplayer"
    "subtitlecat"
    "subf2m"
  ]
  ++ lib.optional hasOpenSubtitles "opensubtitlescom"
  ++ lib.optional hasSubdl "subdl"
  ++ lib.optional hasSubsource "subsource";

  setupSandbox = import ../lib/hardening.nix // {
    Type = "oneshot";
    TimeoutStartSec = "5min";
    ProtectSystem = "strict";
    CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
    IPAddressAllow = "localhost";
    IPAddressDeny = "any";
  };
in
{
  services.bazarr = {
    enable = true;
    inherit (helpers) package;
    group = "media";
    openFirewall = false;
    # Emitted as DYNACONF_* at start, so they win over edits in the web UI.
    settings = {
      general = {
        ip = "127.0.0.1";
        use_sonarr = true;
        use_radarr = true;
        enabled_providers = providers;
        serie_default_enabled = true;
        serie_default_profile = 1;
        movie_default_enabled = true;
        movie_default_profile = 1;
        # an embedded English track counts as having English subtitles
        use_embedded_subs = true;
        # Episode scores are out of 360: series 180, year 90, season 30,
        # episode 30, then a few points for release details. 66% is a match
        # on series, season and episode alone (240), which is all a file
        # named only `Show.S01E01.mkv` can offer; the default 90% needs
        # the year as well, which many sources don't list. Such subtitles
        # are re-timed to the audio below, and Bazarr swaps in a
        # better-scoring one if it finds one within 7 days.
        minimum_score = 66;
        # Bazarr runs this command after every download; never let it be set
        use_postprocessing = false;
        postprocessing_cmd = "";
      };
      # With no auth Bazarr's page hands its API key to anyone on loopback
      # (a DNS-rebinding web page included), and the key can set a
      # post-processing command. Without a `bazarr-ui-password` in sops, use
      # "!" as an unmatchable hash (Bazarr 1.6.3's validate_auth rejects "" on
      # POST /api/system/settings, while verify_password returns False for any
      # malformed hash), so the web UI stays locked and bazarr-setup succeeds.
      auth = {
        type = "form";
        username = if hasUiLogin then "admin" else "locked";
        password = if hasUiLogin then { _secret = config.sops.secrets.bazarr-ui-password.path; } else "!";
      };
      subtitlecat.include_machine_translated = false;
      # Re-time subtitles that didn't match the release (below 90%) to the
      # audio with ffsubsync, which Bazarr bundles; ffmpeg is on its PATH.
      subsync = {
        use_subsync = true;
        use_subsync_threshold = true;
        subsync_threshold = 90;
        use_subsync_movie_threshold = true;
        subsync_movie_threshold = 90;
      };
      # subf2m refuses to start without one, and the site serves browsers
      subf2m.user_agent = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0";
    }
    # API keys and logins are read at start through LoadCredential, never in
    # the store
    // lib.optionalAttrs hasSubdl {
      subdl = {
        api_key._secret = config.sops.secrets.subdl-api-key.path;
        include_ai_translated = false;
      };
    }
    // lib.optionalAttrs hasSubsource {
      subsource.apikey._secret = config.sops.secrets.subsource-api-key.path;
    }
    // lib.optionalAttrs hasOpenSubtitles {
      opensubtitlescom = {
        username._secret = config.sops.secrets.opensubtitles-username.path;
        password._secret = config.sops.secrets.opensubtitles-password.path;
        # hash matching: exact for files with no release info in the name
        use_hash = true;
        include_ai_translated = false;
        include_machine_translated = false;
      };
    };
  };

  # a changed login or key restarts Bazarr (it reads them only at start)
  sops.secrets = lib.genAttrs secretNames (_: {
    restartUnits = [ "bazarr.service" ];
  });

  # Subtitles are written next to the videos on the media drive.
  environment.systemPackages = [ dotsBazarr ];

  systemd.services.bazarr.unitConfig.RequiresMountsFor = [ mediaRoot ];
  # Syncing decodes each video's audio; keep that from slowing the desktop.
  # Keep nixpkgs' bazarr PrivateTmp = "disconnected" (stricter than true) and
  # apply lib/hardening.nix defaults for anything upstream didn't already set.
  systemd.services.bazarr.serviceConfig =
    (lib.mapAttrs (_: lib.mkDefault) (import ../lib/hardening.nix))
    // {
      Nice = 19;
      IOSchedulingClass = "idle";
    };

  # Root only to read three services' private state; no writes, loopback only.
  systemd.services.bazarr-setup = {
    description = "Connect Bazarr to Sonarr/Radarr and set its language profiles";
    wantedBy = [ "multi-user.target" ];
    requires = [ "bazarr.service" ];
    after = [
      "bazarr.service"
      "sonarr.service"
      "radarr.service"
    ];
    # it can take minutes (Bazarr reconnecting to the *arrs): a switch must
    # not restart it and wait. It runs at boot, and by hand when wanted.
    restartIfChanged = false;
    serviceConfig = setupSandbox // {
      # Run asynchronously so waiting on Bazarr/*arrs does not block multi-user.target at boot.
      Type = "exec";
      RuntimeMaxSec = "5min";
      ExecStart = "${helpers.setup}/bin/bazarr-setup";
    };
  };

  # The first search: ten minutes after setup, when the library sync is done.
  systemd.services.bazarr-search = {
    description = "Start Bazarr's missing-subtitle searches";
    requisite = [ "bazarr.service" ];
    after = [ "bazarr-setup.service" ];
    serviceConfig = setupSandbox // {
      ExecStart = "${helpers.setup}/bin/bazarr-setup search";
    };
  };
  systemd.timers.bazarr-search = {
    wantedBy = [ "timers.target" ];
    # restarted with Bazarr (e.g. a new provider), so a search follows
    partOf = [ "bazarr.service" ];
    timerConfig.OnActiveSec = "10min";
  };
}
