{
  config,
  lib,
  pkgs,
  username,
  ...
}:

# Key sounds (after Ryoku's keysounds): a soft click for every key press.
# Off by default.
#
# Wayland keeps key presses away from clients, so something has to read the
# keyboards themselves. Rather than putting you in the `input` group (which
# would let every program you run read every key), a sandboxed relay with a
# dynamic user reads them and passes on only "a key went down": no key codes.
# Its socket is open to the dots-keysounds group alone. The player, a user
# service, makes the click itself (scripts/dots-keysounds.py). What it still
# gives away is *when* keys are pressed, to programs running as you.
let
  cfg = config.dots.keysounds;

  relay = pkgs.writeShellApplication {
    name = "dots-keysounds-relay";
    text = ''exec ${
      pkgs.python3.withPackages (ps: [ ps.evdev ])
    }/bin/python3 -I ${../scripts/dots-keysounds-relay.py} "$@"'';
  };

  player = pkgs.writeShellApplication {
    name = "dots-keysounds";
    runtimeInputs = [ pkgs.pipewire ];
    text = ''exec ${pkgs.python3}/bin/python3 -I ${../scripts/dots-keysounds.py} "$@"'';
  };
in
{
  options.dots.keysounds = {
    enable = lib.mkEnableOption "a click for every key press (a sandboxed relay reads the keyboards)";
    volume = lib.mkOption {
      type = lib.types.numbers.between 0 1;
      default = 0.35;
      description = "Loudness of the click, 0 to 1.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.dots-keysounds = { };
    users.users.${username}.extraGroups = [ "dots-keysounds" ];

    systemd.services.dots-keysounds-relay = {
      description = "Key sounds relay: a tick per key press, no key codes";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = import ../lib/hardening.nix // {
        ExecStart = "${relay}/bin/dots-keysounds-relay";
        DynamicUser = true;
        # a static group: the dynamic user gets it, and so does the socket
        Group = "dots-keysounds";
        SupplementaryGroups = [ "input" ];
        RuntimeDirectory = "dots-keysounds";
        RuntimeDirectoryMode = "0750";
        # the keyboards, read-only, and no other device
        PrivateDevices = false;
        DevicePolicy = "closed";
        DeviceAllow = [ "char-input r" ];
        # it serves one Unix socket and talks to nothing else
        RestrictAddressFamilies = [ "AF_UNIX" ];
        PrivateNetwork = true;
        IPAddressDeny = "any";
        MemoryDenyWriteExecute = true;
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
        UMask = "0117";
        Restart = "on-failure";
        RestartSec = 5;
      };
      # a crash loop gives up instead of spinning
      startLimitIntervalSec = 120;
      startLimitBurst = 5;
    };

    systemd.user.services.dots-keysounds = {
      description = "Key sounds player";
      partOf = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      after = [ "pipewire.service" ];
      environment.DOTS_KEYSOUNDS_VOLUME = toString cfg.volume;
      serviceConfig = {
        ExecStart = "${player}/bin/dots-keysounds";
        Restart = "on-failure";
        RestartSec = 5;
        Nice = 5;
        NoNewPrivileges = true;
        LockPersonality = true;
        RestrictNamespaces = true;
        SystemCallArchitectures = "native";
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };
      startLimitIntervalSec = 120;
      startLimitBurst = 5;
    };

    environment.systemPackages = [ player ];
  };
}
