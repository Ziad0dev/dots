# Policy checks on the *evaluated* NixOS configuration: things that turn into a
# vulnerable or slow machine without any build error telling you so.
#
#   nix eval --json --apply 'cfg: import ./tests/policy.nix { inherit cfg; }' \
#     .#nixosConfigurations.nixos.config
#
# Returns { failures = [ "..." ]; stats = { ... }; }. scripts/audit.sh policy
# prints the failures and exits non-zero when there are any. Only `builtins` is
# used so the expression stays trivially cheap to evaluate.
#
# Every rule is a regression guard for a property the config has today. If you
# change one on purpose, change it here in the same commit.
{ cfg }:
let
  inherit (builtins)
    attrNames
    elem
    filter
    foldl'
    isAttrs
    isString
    length
    match
    ;

  # --- tunables ---------------------------------------------------------------

  # UDP ports allowed to be open on every interface (tailscale's WireGuard port).
  # TCP is expected to be closed globally: open it per-interface instead.
  allowedGlobalUdp = [ 41641 ];

  # Budgets for "the machine got slower to boot / busier in the background".
  # Set a little above today's numbers; raise them deliberately, not by accident.
  maxBootServices = 65; # system units wanted by multi-user/graphical/sysinit (today: 65 with greetd)
  maxTimers = 15; # system timers (today: 11)
  maxUserBootServices = 25; # home-manager user units started with the session

  # Stock NixOS units that legitimately restart fast (display-manager: 200ms).
  crashLoopAllow = [ "display-manager" ];

  # --- helpers ----------------------------------------------------------------

  get =
    path: default: set:
    foldl' (acc: k: if isAttrs acc && acc ? ${k} then acc.${k} else default) set path;

  when = cond: msg: if cond then [ ] else [ msg ];
  anyOf = pred: list: length (filter pred list) > 0;
  names = set: if isAttrs set then attrNames set else [ ];

  unitScale = {
    "" = 1.0;
    us = 1.0e-6;
    usec = 1.0e-6;
    ms = 1.0e-3;
    msec = 1.0e-3;
    s = 1.0;
    sec = 1.0;
    second = 1.0;
    seconds = 1.0;
    m = 60.0;
    min = 60.0;
    minute = 60.0;
    minutes = 60.0;
    h = 3600.0;
    hr = 3600.0;
    hour = 3600.0;
    hours = 3600.0;
  };

  # "30s", "5min", "1h", "100ms", "0.5s", "05s", "2" -> seconds (null if unparseable)
  seconds =
    v:
    let
      s = toString v;
      m = match "0*([0-9]+)(\\.[0-9]+)?[[:space:]]*(us|usec|ms|msec|s|sec|second|seconds|m|min|minutes?|h|hr|hours?)?" s;
    in
    if m == null then
      null
    else
      let
        whole = builtins.elemAt m 0;
        frac = builtins.elemAt m 1;
        n = builtins.fromJSON (whole + toString frac);
        u = builtins.elemAt m 2;
      in
      n * unitScale.${toString u};

  wantedBy = u: u.wantedBy or [ ];
  bootTargets = [
    "multi-user.target"
    "graphical.target"
    "sysinit.target"
    "basic.target"
  ];

  services = cfg.systemd.services;
  timers = cfg.systemd.timers;
  enabledTimers = filter (
    n: (timers.${n}.enable or true) && (timers.${n}.timerConfig or null) != null
  ) (names timers);
  bootServices = filter (
    n: (services.${n}.enable or true) && anyOf (t: elem t bootTargets) (wantedBy services.${n})
  ) (names services);

  hmUser = cfg.home-manager.users or { };
  userBoot = foldl' (
    acc: u:
    let
      us = get [ "systemd" "user" "services" ] { } hmUser.${u};
    in
    # home-manager spells it Install.WantedBy; any non-empty list = started with a session
    acc + length (filter (n: ((us.${n}.Install or { }).WantedBy or [ ]) != [ ]) (names us))
  ) 0 (names hmUser);

  kernelParams = cfg.boot.kernelParams or [ ];
  badParam = "(mitigations=off|nopti|pti=off|nospectre_v[12]|spectre_v2=off|l1tf=off|mds=off|tsx_async_abort=off|retbleed=off|nokaslr|module\\.sig_enforce=0)";

  users = cfg.users.users;
  normalUsers = filter (n: users.${n}.isNormalUser or false) (names users);

  nixCfg = cfg.nix.settings;
  trustedUsers = (nixCfg.trusted-users or [ "root" ]) ++ (nixCfg.extra-trusted-users or [ ]);
  substituters = (nixCfg.substituters or [ ]) ++ (nixCfg.extra-substituters or [ ]);
  isPlainHttp = s: isString s && match "[Hh][Tt][Tt][Pp]://.*" s != null;
  sudoRules = cfg.security.sudo.extraRules or [ ];

  fastTimers = filter (
    n:
    let
      tc = timers.${n}.timerConfig;
      secs = map (k: seconds (tc.${k} or "")) [
        "OnUnitActiveSec"
        "OnUnitInactiveSec"
        "OnActiveSec"
      ];
    in
    anyOf (x: x != null && x < 60) secs
  ) enabledTimers;

  crashLoops = filter (
    n:
    let
      sc = services.${n}.serviceConfig or { };
      r = sc.Restart or "no";
      rs = seconds (sc.RestartSec or "");
    in
    (services.${n}.enable or true)
    && !elem n crashLoopAllow
    && elem r [
      "always"
      "on-failure"
      "on-abnormal"
      "on-abort"
    ]
    && rs != null
    && rs < 1
  ) (names services);

  failures = builtins.concatLists [
    # ---- security -------------------------------------------------------------
    (when cfg.networking.firewall.enable "firewall is disabled")
    (when ((cfg.networking.firewall.allowedTCPPorts or [ ]) == [ ])
      "TCP ports are open on every interface (${toString cfg.networking.firewall.allowedTCPPorts}); open them per interface"
    )
    (when (
      (cfg.networking.firewall.allowedTCPPortRanges or [ ]) == [ ]
    ) "TCP port ranges are open on every interface; open them per interface")
    (when (filter (p: !elem p allowedGlobalUdp) (cfg.networking.firewall.allowedUDPPorts or [ ]) == [ ])
      "unexpected UDP port(s) open on every interface: ${
        toString (filter (p: !elem p allowedGlobalUdp) cfg.networking.firewall.allowedUDPPorts)
      }"
    )
    (when (
      (cfg.networking.firewall.allowedUDPPortRanges or [ ]) == [ ]
    ) "UDP port ranges are open on every interface; open them per interface")
    (when (!anyOf (p: match ".*${badParam}.*" p != null) kernelParams)
      "kernel parameter turns off a CPU/KASLR mitigation: ${
        toString (filter (p: match ".*${badParam}.*" p != null) kernelParams)
      }"
    )
    (when (
      toString (get [ "kernel" "sysctl" "kernel.kptr_restrict" ] 1 cfg.boot) != "0"
    ) "kernel.kptr_restrict = 0 leaks kernel addresses")
    (when (
      !(cfg.services.openssh.enable or false)
      || (
        (get [ "settings" "PasswordAuthentication" ] true cfg.services.openssh) == false
        && (get [ "settings" "KbdInteractiveAuthentication" ] true cfg.services.openssh) == false
        && !elem (get [ "settings" "PermitRootLogin" ] "prohibit-password" cfg.services.openssh) [
          "yes"
        ]
      )
    ) "sshd is enabled with password/PAM auth or root login allowed")
    (when cfg.security.sudo.wheelNeedsPassword "sudo no longer asks wheel users for a password")
    (when (cfg.security.sudo.execWheelOnly or false
    ) "sudo is executable by non-wheel users (security.sudo.execWheelOnly is off)")
    (when (
      !(get [ "loader" "systemd-boot" "enable" ] false cfg.boot)
      || !(get [ "loader" "systemd-boot" "editor" ] true cfg.boot)
    ) "systemd-boot kernel command-line editor is enabled (allows init=/bin/sh boot bypass)")
    (when (
      !(cfg ? dots && cfg.dots ? canary)
      || ((cfg.dots.canary.enable or false) && (cfg.dots.canary.watchPersistence or false))
    ) "dots.canary or its persistence watcher is disabled")
    (when (
      !anyOf (
        r: anyOf (c: c.command == "ALL" && elem "NOPASSWD" (c.options or [ ])) (r.commands or [ ])
      ) sudoRules
    ) "a sudo rule grants passwordless ALL")
    (when (filter (u: u != "root") trustedUsers == [ ])
      "nix trusted-users contains non-root entries (trusted = root-equivalent): ${toString trustedUsers}"
    )
    (when ((nixCfg.sandbox or true) == true) "nix build sandbox is disabled or relaxed")
    (when ((nixCfg.require-sigs or true) == true) "nix require-sigs is disabled")
    (when (
      !anyOf isPlainHttp substituters
    ) "a nix substituter uses plain http: ${toString (filter isPlainHttp substituters)}")
    (when (
      (nixCfg.accept-flake-config or false) == false
    ) "nix accept-flake-config = true lets any flake set substituters and trusted keys")
    (when (!(cfg.users.allowNoPasswordLogin or false)) "users.allowNoPasswordLogin is enabled")
    (when (
      !anyOf (u: (users.${u}.password or null) != null || (users.${u}.initialPassword or null) != null) (
        names users
      )
    ) "a user has a plaintext password/initialPassword (world-readable in the nix store)")
    (when (
      !anyOf (
        u:
        anyOf (
          g:
          elem g [
            "docker"
            "lxd"
          ]
        ) (users.${u}.extraGroups or [ ])
      ) normalUsers
    ) "a normal user is in the docker/lxd group (root-equivalent); use rootless docker")
    (when (
      (users.root.hashedPassword or "!") != "" && (users.root.initialHashedPassword or "!") != ""
    ) "root has an empty password")

    # ---- performance ----------------------------------------------------------
    (when (
      (cfg.zramSwap.enable or false) || length (cfg.swapDevices or [ ]) > 0
    ) "no swap at all (zram or a swap device): memory pressure will freeze the desktop")
    (when (fastTimers == [ ]) "timer(s) fire more than once a minute: ${toString fastTimers}")
    (when (
      crashLoops == [ ]
    ) "service(s) restart in under a second when they fail (CPU burn loop): ${toString crashLoops}")
    (when (length bootServices <= maxBootServices)
      "${toString (length bootServices)} system units start at boot (budget ${toString maxBootServices}): boot and idle load are creeping up"
    )
    (when (
      length enabledTimers <= maxTimers
    ) "${toString (length enabledTimers)} system timers (budget ${toString maxTimers})")
    (when (userBoot <= maxUserBootServices)
      "${toString userBoot} home-manager user units start at login (budget ${toString maxUserBootServices})"
    )
    (when (
      (cfg.services.beesd.filesystems or { }) == { }
    ) "beesd (continuous dedup) is enabled: constant disk and CPU use")
  ];
in
{
  inherit failures;
  stats = {
    bootServices = length bootServices;
    timers = length enabledTimers;
    userBootServices = userBoot;
    kernelParams = length kernelParams;
  };
}
