{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let

  replayDir = "${config.users.users.${username}.home}/Videos/Replays";
  inherit (config.dots.recording) monitor;

  gsr = pkgs.gpu-screen-recorder.override { inherit (config.security) wrapperDir; };
in
{
  # the screen-recording shim records the focused output instead
  options.dots.recording.monitor = lib.mkOption {
    type = lib.types.strMatching "[A-Za-z0-9._-]+";
    default = "DP-1";
    description = "Output the replay buffer captures.";
  };

  config = {
    programs.gpu-screen-recorder.enable = true;

    environment.systemPackages = with pkgs; [
      gpu-screen-recorder-gtk
    ];

    # tmpfiles creates missing parents as root, so ~/Videos is listed too
    systemd.tmpfiles.rules = [
      "d ${dirOf replayDir} 0755 ${username} users -"
      "d ${replayDir} 0700 ${username} users -"
    ];

    systemd.user.services.gsr-replay = {
      description = "gpu-screen-recorder replay buffer";

      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      unitConfig = {
        StartLimitIntervalSec = 60;
        StartLimitBurst = 5;
      };

      serviceConfig = {
        Type = "simple";

        ExecStart = lib.concatStringsSep " " [
          (lib.getExe gsr)
          "-w ${monitor}"
          "-f 60"
          "-c mp4"
          # H.264 + AAC so clips play when shared (Discord can't play HEVC
          # or Opus-in-mp4)
          "-k h264"
          "-ac aac"
          "-q very_high"
          "-a default_output"
          "-r 300"
          "-o %h/Videos/Replays"
        ];

        ExecReload = "${pkgs.coreutils}/bin/kill -USR1 $MAINPID";
        Restart = "on-failure";
        RestartSec = 5;
        Nice = -5;
      };
    };
  };
}
