{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dots.cloudBackup;

  backupBin = pkgs.writeShellApplication {
    name = "dots-cloud-backup";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
      python3
      rclone
      util-linux
    ];
    runtimeEnv = {
      DOTS_CLOUD_REMOTE = cfg.remote;
      DOTS_CLOUD_DEST = cfg.dest;
      DOTS_CLOUD_BWLIMIT = cfg.bwlimit;
      DOTS_CLOUD_MIN_FREE_GIB = toString cfg.minFreeGiB;
      DOTS_CLOUD_SOURCES = lib.concatStringsSep "\n" cfg.sources;
      DOTS_CLOUD_CLIENT_ID_FILE = cfg.clientIdFile;
      DOTS_CLOUD_CLIENT_SECRET_FILE = cfg.clientSecretFile;
    };
    text = ''exec ${pkgs.dots-cli}/bin/dots-cli dots-cloud-backup "$@"'';
  };
in
{
  options.dots.cloudBackup = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable non-destructive rclone cloud backup of selected non-sensitive media.";
    };

    remote = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-]+";
      default = "gdrive";
      description = "rclone remote name configured via `rclone config`.";
    };

    dest = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._/-]+";
      default = "dots-backup";
      description = "Destination folder on the rclone remote.";
    };

    bwlimit = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[KMGkmg]?";
      default = "20M";
      description = "Bandwidth limit passed to rclone (--bwlimit).";
    };

    minFreeGiB = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 250;
      description = "Stop copying if the remote reports less than this many GiB free.";
    };

    sources = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = [
        "/mnt/media/music"
        "/mnt/media/playlists"
        "/mnt/media/wallpapers"
        "/mnt/media/books"
        "/mnt/media/bookD"
        "/mnt/media/callib"
        "/mnt/media/papers"
        "/mnt/media/images"
      ];
      description = "Local directories copied to the remote (non-sensitive media only).";
    };

    onCalendar = lib.mkOption {
      type = lib.types.strMatching "[^[:space:]].*";
      default = "daily";
      description = "systemd timer schedule for dots-cloud-backup.timer.";
    };

    clientIdFile = lib.mkOption {
      type = lib.types.strMatching "/.*";
      default = "/run/secrets/rclone-gdrive-client-id";
      description = "Path to a file containing the Google OAuth client_id (e.g. decrypted by sops-nix).";
    };

    clientSecretFile = lib.mkOption {
      type = lib.types.strMatching "/.*";
      default = "/run/secrets/rclone-gdrive-client-secret";
      description = "Path to a file containing the Google OAuth client_secret (e.g. decrypted by sops-nix).";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      pkgs.rclone
      backupBin
    ];

    systemd.user.services.dots-cloud-backup = {
      Unit = {
        Description = "Copy non-sensitive media to cloud storage";
        ConditionPathExists = "%h/.config/rclone/rclone.conf";
        # Long-running oneshot: don't interrupt or block `nh os switch` while uploading.
        X-SwitchMethod = "keep-old";
      }
      // lib.optionalAttrs (lib.any (lib.hasPrefix "/mnt/media/") cfg.sources) {
        ConditionPathIsMountPoint = "/mnt/media";
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${backupBin}/bin/dots-cloud-backup run";
        Environment = [ "GOMEMLIMIT=1500MiB" ];
        Nice = 19;
        IOSchedulingClass = "idle";
        MemoryHigh = "2G";
      };
    };

    systemd.user.timers.dots-cloud-backup = {
      Unit.Description = "Daily offsite cloud backup of non-sensitive media";
      Timer = {
        OnCalendar = cfg.onCalendar;
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
