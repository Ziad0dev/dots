{
  lib,
  pkgs,
}:

let
  hardening = import ./hardening.nix;

  browserHardening =
    (removeAttrs hardening [
      "CapabilityBoundingSet"
      "PrivateDevices"
      "RestrictNamespaces"
    ])
    // {
      ProtectSystem = "strict";
    };

  # VPN-Confinement binds the netns resolv.conf onto /etc/resolv.conf, which
  # follows the symlink to resolved's stub-resolv.conf. resolved replaces that
  # file whenever its config changes (tailscale pushing its search domain at
  # boot), which drops the mount and leaves the service on 127.0.0.53. A
  # private /run/systemd/resolve keeps the bind out of resolved's reach.
  netnsResolv = {
    TemporaryFileSystem = [ "/run/systemd/resolve" ];
    BindReadOnlyPaths = [ "/etc/netns/wg/resolv.conf:/run/systemd/resolve/stub-resolv.conf" ];
  };

  # runs after the module has installed qBittorrent.conf from the store
  mkQbtPassword =
    { qbtConf, secretPath }:
    pkgs.writeShellApplication {
      name = "qbittorrent-webui-password";
      runtimeInputs = with pkgs; [
        coreutils
        gawk
      ];
      text = ''
        conf=${lib.escapeShellArg qbtConf}
        secret=${lib.escapeShellArg secretPath}
        [ -s "$secret" ] || { echo "qBittorrent WebUI password secret is empty" >&2; exit 1; }
        tmp=$(mktemp "$conf.XXXXXX")
        trap 'rm -f -- "$tmp"' EXIT
        # Read the secret directly inside awk instead of ENVIRON so it never
        # enters process environment, and strip any existing Password_PBKDF2 line.
        awk -v secret="$secret" '
          BEGIN {
            if ((getline pw < secret) <= 0 || pw == "") exit 1
            close(secret)
          }
          /^WebUI\\Password_PBKDF2=/ { next }
          { print }
          $0 == "[Preferences]" { print "WebUI\\Password_PBKDF2=" pw }
        ' "$conf" >"$tmp"
        chmod 600 "$tmp"
        mv -f -- "$tmp" "$conf"
        trap - EXIT
      '';
    };

  # Nicotine+ runs from a system unit (only those can join the namespace) but
  # draws on your desktop: Wayland, the session bus and the user manager are
  # sockets in the runtime dir, which work from any network namespace. Take
  # the session's environment (display, theme, PATH for slsk-import) from the
  # user manager rather than guessing it. Lines are exported as data, never
  # evaluated; $'…'-quoted values (control characters) are skipped.
  nicotineSession = pkgs.writeShellApplication {
    name = "nicotine-session";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      XDG_RUNTIME_DIR="/run/user/$(id -u)"
      export XDG_RUNTIME_DIR
      if [ ! -S "$XDG_RUNTIME_DIR/bus" ]; then
        echo "nicotine: no desktop session to show the window on" >&2
        exit 1
      fi
      export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
      env_file=$(mktemp)
      trap 'rm -f -- "$env_file"' EXIT
      systemctl --user show-environment >"$env_file"
      while IFS= read -r line; do
        case "$line" in
          *"\$'"*) continue ;;
        esac
        if [[ "$line" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
          export "''${line?}"
        fi
      done <"$env_file"
      rm -f -- "$env_file"
      trap - EXIT
      if [ -z "''${WAYLAND_DISPLAY:-}" ]; then
        echo "nicotine: the session has no Wayland display" >&2
        exit 1
      fi
      exec ${lib.getExe pkgs.nicotine-plus} "$@"
    '';
  };
  mkFirewallCommands =
    {
      nsAddr,
      bridgeAddr,
      webPort,
      indexerPort,
      qbtClients,
    }:
    let
      qbtJump = "OUTPUT -d ${nsAddr} -p tcp --dport ${toString webPort} -j qbt-webui";
      forwardRule = "FORWARD -d ${nsAddr} -p tcp -m multiport --dports ${toString webPort},${toString indexerPort} ! -i tailscale0 -j DROP";
    in
    {
      extraCommands = ''
        # wg-br is VPN-Confinement's bridge for the wg namespace
        iptables -w -D INPUT -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 7878 -j ACCEPT 2>/dev/null || true
        iptables -w -I INPUT 1 -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 7878 -j ACCEPT
        iptables -w -D INPUT -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 8989 -j ACCEPT 2>/dev/null || true
        iptables -w -I INPUT 1 -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 8989 -j ACCEPT
        iptables -w -D ${forwardRule} 2>/dev/null || true
        iptables -w -I ${forwardRule}
        iptables -w -N qbt-webui 2>/dev/null || iptables -w -F qbt-webui
        ${lib.concatMapStrings (u: ''
          iptables -w -A qbt-webui -m owner --uid-owner ${u} -j RETURN
        '') qbtClients}
        iptables -w -A qbt-webui -p tcp -j REJECT --reject-with tcp-reset
        iptables -w -D ${qbtJump} 2>/dev/null || true
        iptables -w -I ${qbtJump}
      '';
      extraStopCommands = ''
        iptables -w -D INPUT -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 7878 -j ACCEPT 2>/dev/null || true
        iptables -w -D INPUT -i wg-br -s ${nsAddr} -d ${bridgeAddr} -p tcp --dport 8989 -j ACCEPT 2>/dev/null || true
        iptables -w -D ${forwardRule} 2>/dev/null || true
        iptables -w -D ${qbtJump} 2>/dev/null || true
        iptables -w -F qbt-webui 2>/dev/null || true
        iptables -w -X qbt-webui 2>/dev/null || true
      '';
    };
in
{
  inherit
    hardening
    browserHardening
    netnsResolv
    mkQbtPassword
    mkFirewallCommands
    nicotineSession
    ;
}
