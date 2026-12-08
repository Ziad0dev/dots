{
  config,
  lib,
  pkgs,
  username,
  ...
}:

let
  vpnLib = import ../lib/vpn.nix { inherit lib pkgs; };
  inherit (vpnLib)
    hardening
    browserHardening
    netnsResolv
    nicotineSession
    ;
  waitForVpnDns = import ../lib/vpn-ready.nix pkgs;

  wgConfig = "/etc/wireguard/mullvad.conf";
  mullvadDns = "100.64.0.7";
  mullvadFallbackDns = "10.64.0.1";

  tailnet = "100.64.0.0/10";

  webPort = 8081;
  indexerPort = 9696;
  torrentPort = 51413;
  mediaRoot = "/mnt/media";

  # The Web UI password hash comes from sops, not the (public) config. sops
  # keeps key names in clear text, so the secret is only declared once the key
  # is in the file: sops-nix would fail every secret over a missing one.
  qbtSecret = "qbittorrent-webui-password";
  qbtHasSecret =
    config.dots.secrets.enable
    && lib.hasInfix "\n${qbtSecret}:" ("\n" + builtins.readFile config.dots.secrets.file);
  qbtPassword = vpnLib.mkQbtPassword {
    qbtConf = "${config.services.qbittorrent.profileDir}/qBittorrent/config/qBittorrent.conf";
    secretPath = config.sops.secrets.${qbtSecret}.path;
  };

  # The Web UI skips auth only for the host bridge address, and every host
  # process reaches the namespace from that address. Only these users may connect.
  qbtClients = [
    config.services.sonarr.user
    config.services.radarr.user
    username
  ];
  fwRules = vpnLib.mkFirewallCommands {
    nsAddr = config.vpnNamespaces.wg.namespaceAddress;
    bridgeAddr = config.vpnNamespaces.wg.bridgeAddress;
    inherit webPort indexerPort qbtClients;
  };
in
{
  systemd.services.wg-dns = {
    description = "Pin the Mullvad resolver in the WireGuard config";
    wantedBy = [ "wg.service" ];
    unitConfig.ConditionPathExists = wgConfig;
    before = [ "wg.service" ];
    serviceConfig = hardening // {
      Type = "oneshot";
      PrivateNetwork = true;
      # sed -i writes a temp file next to the target: /etc/wireguard, or the
      # sops secret under /run when the config comes from sops
      ReadWritePaths = [
        "/etc/wireguard"
        "-/run/secrets.d"
      ];
      ExecStart = "${pkgs.gnused}/bin/sed -i --follow-symlinks 's|^DNS = .*|DNS = ${mullvadDns}|' ${wgConfig}";
    };
  };

  systemd.services.wg-resolv-options = {
    description = "Serialise A/AAAA lookups inside the wg namespace";
    wantedBy = [ "wg.service" ];
    bindsTo = [ "wg.service" ];
    unitConfig.ConditionPathExists = wgConfig;
    after = [ "wg.service" ];
    before = [
      "prowlarr.service"
      "flaresolverr.service"
      "qbittorrent.service"
    ];
    serviceConfig = hardening // {
      Type = "oneshot";
      RemainAfterExit = true;
      PrivateNetwork = true;
      ReadWritePaths = [ "/etc/netns/wg" ];
      ExecStart = "${pkgs.writeShellScript "wg-resolv-options" ''
        ${pkgs.coreutils}/bin/printf '%s\n' \
          "nameserver ${mullvadDns}" \
          "nameserver ${mullvadFallbackDns}" \
          "options single-request-reopen timeout:2 attempts:3" \
          > /etc/netns/wg/resolv.conf
      ''}";
    };
  };

  # The desktop can be installed before its age key and encrypted Mullvad
  # config are restored. Do not run the upstream wg-up script against a
  # missing file (it emits a confusing shell arithmetic error).
  systemd.services.wg.unitConfig.ConditionPathExists = wgConfig;

  # Keep FlareSolverr and Prowlarr on the same address family for Cloudflare
  # sessions. Disabling IPv6 in this namespace fixed uIndex's challenge/retry.
  # wg-up creates the namespace before ExecStartPost runs; applying it here
  # also reapplies the setting whenever wg.service recreates the namespace.
  systemd.services.wg.serviceConfig.ExecStartPost = lib.mkAfter [
    "${pkgs.iproute2}/bin/ip netns exec wg ${pkgs.procps}/bin/sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1"
  ];

  systemd.tmpfiles.rules = [
    "d /etc/netns/wg 0755 root root -"
  ];

  vpnNamespaces.wg = {
    enable = true;
    wireguardConfigFile = wgConfig;
    allowedIngress = [ tailnet ];
    allowedEgress = [ config.vpnNamespaces.wg.bridgeAddress ];
    portMappings = [
      {
        from = webPort;
        to = webPort;
      }
      {
        from = indexerPort;
        to = indexerPort;
      }
    ];
  };

  networking.firewall = {
    inherit (fwRules) extraCommands extraStopCommands;
  };

  users.users.qbittorrent = {
    isSystemUser = true;
    group = "media";
  };

  services.qbittorrent = {
    enable = true;
    user = "qbittorrent";
    group = "media";
    webuiPort = webPort;
    torrentingPort = torrentPort;
    openFirewall = false;
    serverConfig = {
      LegalNotice.Accepted = true;
      Preferences.WebUI = {
        Address = config.vpnNamespaces.wg.namespaceAddress;
        AuthSubnetWhitelistEnabled = true;
        AuthSubnetWhitelist = "${config.vpnNamespaces.wg.bridgeAddress}/32";
        LocalHostAuth = true;
        Username = "admin";
        # Password_PBKDF2: from sops (qbtPassword above)
      };
      BitTorrent.Session = {
        DefaultSavePath = "${mediaRoot}/.incoming";
        TempPathEnabled = false;
        DiskIOType = "SimplePreadPwrite";
        UseUPnP = false;
        MaxRatio = 2;
        MaxRatioAction = 0;
        GlobalMaxSeedingMinutes = 1440;
      };
    };
  };

  systemd.services.qbittorrent = {
    unitConfig.ConditionPathExists = wgConfig;
    vpnConfinement = {
      enable = true;
      vpnNamespace = "wg";
    };
    unitConfig.RequiresMountsFor = [ mediaRoot ];
    serviceConfig =
      (lib.mapAttrs (_: lib.mkDefault) hardening)
      // netnsResolv
      // {
        MemoryHigh = "2G";
        ExecStartPre = lib.mkIf qbtHasSecret (lib.mkAfter [ "${lib.getExe qbtPassword}" ]);
      };
  };

  sops.secrets.${qbtSecret} = lib.mkIf qbtHasSecret {
    owner = config.services.qbittorrent.user;
    restartUnits = [ "qbittorrent.service" ];
  };

  services.prowlarr = {
    enable = true;
    openFirewall = false;
  };

  systemd.services.prowlarr = {
    unitConfig = {
      ConditionPathExists = wgConfig;
      StartLimitIntervalSec = 120;
      StartLimitBurst = 5;
    };
    vpnConfinement = {
      enable = true;
      vpnNamespace = "wg";
    };
    serviceConfig =
      hardening
      // netnsResolv
      // {
        ExecStartPre = lib.getExe waitForVpnDns;
        TimeoutStartSec = 180;
        Restart = "on-failure";
        RestartSec = 10;
      };
  };

  services.flaresolverr = {
    enable = true;
    openFirewall = false;
  };

  systemd.services.flaresolverr = {
    unitConfig.ConditionPathExists = wgConfig;
    environment.HOST = "127.0.0.1";
    vpnConfinement = {
      enable = true;
      vpnNamespace = "wg";
    };
    serviceConfig =
      browserHardening
      // netnsResolv
      // {
        ExecStartPre = lib.getExe waitForVpnDns;
        TimeoutStartSec = 180;
      };
  };

  # Nicotine+ (Soulseek) through Mullvad, so its peer-to-peer traffic leaves
  # in the tunnel and the LAN router's intrusion detection never sees it (it
  # alerted on every download). The namespace has no route but the tunnel:
  # if the tunnel is down, Nicotine+ is offline rather than on the LAN.
  # Mullvad forwards no ports, so peers that are also firewalled can't reach
  # you; most transfers still work. `nicotine-vpn` (home/soulseek/scripts.nix) starts
  # it; quitting from the window stops the unit.
  systemd.services.nicotine = {
    description = "Nicotine+ (Soulseek) through the Mullvad tunnel";
    unitConfig.ConditionPathExists = wgConfig;
    # a switch mustn't close the window and cut transfers short
    restartIfChanged = false;
    vpnConfinement = {
      enable = true;
      vpnNamespace = "wg";
    };
    serviceConfig =
      # a GUI as you: it needs your home (config, downloads, the beets import
      # its folder hook runs), the runtime dir's sockets, and the GPU, which
      # ProtectClock's implied device allow-list would hide
      (removeAttrs hardening [
        "ProtectHome"
        "PrivateDevices"
        "ProtectClock"
      ])
      // netnsResolv
      // {
        User = username;
        Group = config.users.users.${username}.group;
        ExecStart = lib.getExe nicotineSession;
      };
  };

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      var verbs = ["start", "stop", "restart"];
      if (action.id == "org.freedesktop.systemd1.manage-units"
          && subject.user == "${username}"
          && action.lookup("unit") == "nicotine.service"
          && verbs.indexOf(action.lookup("verb")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';
}
