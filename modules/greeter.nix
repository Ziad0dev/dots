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
  nixosLogo = ../config/quickshell/rise/assets/nixos-logo.png;
  logoTintShader = ../config/quickshell/rise/shaders/logo-tint.frag.qsb;

  greeterPkg =
    pkgs.runCommand "dots-quickshell-greeter"
      {
        nativeBuildInputs = [ pkgs.jq ] ++ lib.optional cfg.wallpaper pkgs.imagemagick;
      }
      ''
        mkdir -p "$out/greeter"
        cp ${greeterSrc}/*.qml "$out/greeter/"
        cp ${nixosLogo} "$out/greeter/nixos-logo.png"
        cp ${logoTintShader} "$out/greeter/logo-tint.frag.qsb"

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

  greeterHyprConf = pkgs.writeText "dots-greeter-hypr.lua" ''
    hl.config({
      misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        disable_autoreload = true,
        force_default_wallpaper = 0,
        background_color = 0x161616,
        vrr = 0,
      },
      animations = {
        enabled = false,
      },
      decoration = {
        blur = { enabled = false },
        shadow = { enabled = false },
      },
      xwayland = {
        enabled = false,
      },
      ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
      },
      debug = {
        disable_logs = true,
      },
      input = {
        follow_mouse = 1,
      },
    })

    -- Optional root-owned machine-local monitor layout (same table format as
    -- ~/.config/dots-local/hypr/monitors.lua, kept out of the public repo).
    -- Kept under /etc/dots (root-owned) rather than user-writable /var/lib/dots-theme
    -- so the greeter user never executes user-writable Lua.
    local ok, profiles = pcall(dofile, "/etc/dots/greeter-monitors.lua")
    if ok and type(profiles) == "table" then
      for _, m in ipairs(profiles) do
        if type(m) == "table" and type(m.output) == "string" then
          hl.monitor({
            output = m.output,
            mode = m.mode or "highrr",
            position = m.position or "auto",
            scale = m.scale or "auto",
            transform = m.transform,
          })
        end
      end
    end
    hl.monitor({ output = "", mode = "highrr", position = "auto", scale = "auto" })

    hl.on("hyprland.start", function()
      hl.exec_cmd([[${pkgs.runtimeShell} -c '${lib.getExe pkgs.quickshell} -p ${greeterPkg}/greeter/shell.qml; ${hyprPkg}/bin/hyprctl eval "hl.dispatch(hl.dsp.exit())"']])
    end)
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
      # Keep the greeter compositor lean: skip systemd graphical-session target
      # activation (portals, PipeWire, user units) and session D-Bus/AT-SPI.
      export HYPRLAND_NO_SD_VARS=1
      export HYPRLAND_NO_SD_NOTIFY=1
      export HYPRLAND_NO_SD_TARGET=1
      unset DBUS_SESSION_BUS_ADDRESS
      export QT_NO_ACCESSIBILITY=1
      export XCURSOR_THEME="Bibata-Modern-Classic"
      export XCURSOR_SIZE="24"
      export XCURSOR_PATH="/run/current-system/sw/share/icons"
      export DOTS_GREETER_USER=${lib.escapeShellArg username}
      export DOTS_GREETER_LIVE=${if cfg.live then "1" else "0"}
      export DOTS_GREETER_WALLPAPER=${if cfg.wallpaper then "1" else "0"}
      export DOTS_GREETER_CMD=${lib.escapeShellArg (toString hyprSessionCmd)}
      export DOTS_GREETER_LABEL="Hyprland"
      ${lib.optionalString config.programs.sway.enable ''
        export DOTS_GREETER_ALT_CMD=${lib.escapeShellArg (toString swaySessionCmd)}
        export DOTS_GREETER_ALT_LABEL="Sway"
      ''}
      # Launch through start-hyprland so Hyprland has a watchdog FD and does
      # not show the "debugging environment" warning on the login screen.
      exec ${hyprPkg}/bin/start-hyprland --no-nixgl --path ${hyprPkg}/bin/Hyprland -- --config ${greeterHyprConf}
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
      default = false;
      description = "Show a dimmed, blurred wallpaper behind the greeter instead of the flat Omarchy theme background.";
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
