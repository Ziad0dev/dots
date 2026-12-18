{
  config,
  lib,
  pkgs,
  username,
  ...
}:
let
  cfg = config.dots.greeter;
  themeDir = ../config/themes + "/${cfg.theme}";
  greeterSrc = ../config/quickshell/greeter;
  nixosArt = ../config/quickshell/rise/NixosArt.js;

  greeterPkg =
    pkgs.runCommand "dots-quickshell-greeter"
      {
        nativeBuildInputs = [
          pkgs.jq
          pkgs.imagemagick
        ];
      }
      ''
        mkdir -p "$out/greeter" "$out/rise"
        cp ${greeterSrc}/*.qml "$out/greeter/"
        cp ${nixosArt} "$out/rise/NixosArt.js"

        set -a
        . ${themeDir}/colors.sh
        set +a

        wp=""
        ${lib.optionalString cfg.wallpaper ''
          for f in ${themeDir}/wallpaper.*; do
            [ -f "$f" ] || continue
            magick "$f[0]" -resize 2560x -blur 0x18 -modulate 45 "$out/greeter/wallpaper.jpg"
            wp="file://$out/greeter/wallpaper.jpg"
            break
          done
        ''}

        jq -n \
          --arg background "$background" \
          --arg foreground "$foreground" \
          --arg accent "$accent" \
          --arg error "$red" \
          --arg warn "$yellow" \
          --arg wallpaper "$wp" \
          '{
            background: $background,
            foreground: $foreground,
            accent: $accent,
            error: $error,
            warn: $warn,
            wallpaper: $wallpaper
          }' >"$out/greeter/defaults.json"
      '';

  hyprPkg = config.programs.hyprland.package;

  greeterHyprConf = pkgs.writeText "dots-greeter-hypr.conf" ''
    misc {
      disable_hyprland_logo = true
      disable_splash_rendering = true
      background_color = 0x161616
    }
    animations {
      enabled = false
    }
    exec-once = ${lib.getExe pkgs.quickshell} -p ${greeterPkg}/greeter/shell.qml; ${hyprPkg}/bin/hyprctl dispatch exit
  '';

  mkSessionWrapper =
    name: target:
    pkgs.writeShellScript "dots-session-${name}" ''
      [ -r /etc/profile ] && . /etc/profile
      hm_vars="/etc/profiles/per-user/$USER/etc/profile.d/hm-session-vars.sh"
      [ -r "$hm_vars" ] && . "$hm_vars"
      exec ${target}
    '';

  hyprSessionCmd = mkSessionWrapper "hyprland" "start-hyprland";
  swaySessionCmd = mkSessionWrapper "sway" "sway";

  greeterSession = pkgs.writeShellApplication {
    name = "dots-greeter-session";
    runtimeInputs = [
      hyprPkg
      pkgs.quickshell
    ];
    text = ''
      export XCURSOR_THEME="Bibata-Modern-Classic"
      export XCURSOR_SIZE="24"
      export XCURSOR_PATH="/run/current-system/sw/share/icons"
      export DOTS_GREETER_USER=${lib.escapeShellArg username}
      export DOTS_GREETER_LIVE=${if cfg.live then "1" else "0"}
      export DOTS_GREETER_CMD=${lib.escapeShellArg (toString hyprSessionCmd)}
      export DOTS_GREETER_LABEL="Hyprland"
      ${lib.optionalString config.programs.sway.enable ''
        export DOTS_GREETER_ALT_CMD=${lib.escapeShellArg (toString swaySessionCmd)}
        export DOTS_GREETER_ALT_LABEL="Sway"
      ''}
      exec ${hyprPkg}/bin/Hyprland --config ${greeterHyprConf}
    '';
  };
in
{
  options.dots.greeter = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable the greetd + Quickshell login greeter.";
    };

    theme = lib.mkOption {
      type = lib.types.enum (import ../lib/themes.nix lib);
      default = "kanagawa";
      description = "Theme under config/themes whose colors.sh is baked into the greeter.";
    };

    wallpaper = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Bake a pre-blurred copy of the theme wallpaper behind the greeter.";
    };

    live = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Let themectl override greeter colours via /var/lib/dots-theme/greeter.json.";
    };
  };

  config = lib.mkMerge [
    {
      environment.systemPackages = [ pkgs.bibata-cursors ];
    }

    (lib.mkIf cfg.enable {
      systemd.tmpfiles.rules = lib.mkIf cfg.live [
        "d /var/lib/dots-theme 0755 ${username} users -"
      ];

      services.greetd = {
        enable = true;
        settings.default_session = {
          command = lib.getExe greeterSession;
          user = "greeter";
        };
      };

      # Keep pam-gnupg unlocking the GPG key behind pass on login (modules/secrets.nix).
      security.pam.services.greetd.gnupg.enable = true;

      # Narrow polkit rule so the greeter's reboot/poweroff pills work without broad privileges.
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (subject.user == "greeter" &&
              (action.id == "org.freedesktop.login1.reboot" ||
               action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
               action.id == "org.freedesktop.login1.power-off" ||
               action.id == "org.freedesktop.login1.power-off-multiple-sessions")) {
            return polkit.Result.YES;
          }
        });
      '';
    })
  ];
}
