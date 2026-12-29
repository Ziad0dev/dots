{
  config,
  lib,
  pkgs,
  ...
}:

let

  cpuProfile = "responsive";

  isPassive = cpuProfile == "passive";
  isMax = cpuProfile == "max";
  usesPPD = cpuProfile == "responsive";
in
{

  # On impermanence /var/lib is tmpfs, where a swapfile makes no sense.
  swapDevices = lib.mkIf (!config.dots.impermanence.enable) [
    {
      device = "/var/lib/swapfile";
      size = 8 * 1024;
    }
  ];

  zramSwap.priority = 100;

  boot.kernelModules = [ "tcp_bbr" ];

  boot.kernel.sysctl = {

    "vm.swappiness" = 180;

    "vm.page-cluster" = 0;

    "vm.vfs_cache_pressure" = 50;

    "vm.dirty_bytes" = 268435456;
    "vm.dirty_background_bytes" = 134217728;

    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 1024;

    # TCP BBR + fq pacing for higher sustained throughput and lower latency
    # (ingress download shaping still uses CAKE on ifb-sqm in modules/sqm.nix).
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_fastopen" = 3;
    "net.ipv4.tcp_slow_start_after_idle" = 0;
    "net.ipv4.tcp_mtu_probing" = 1;
    "net.core.netdev_max_backlog" = 16384;
  };

  # NVMe drives have deep hardware queues; `none` avoids redundant software
  # scheduler locking (mq-deadline). SATA/USB drives keep their default (bfq).
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="none"
  '';

  systemd.oomd = {
    enableUserSlices = true;
    settings.OOM = {

      DefaultMemoryPressureDurationSec = "20s";
    };
  };

  systemd.services.nix-daemon.serviceConfig = {
    MemoryAccounting = true;

    MemoryHigh = "50%";
    MemoryMax = "75%";

    OOMScoreAdjust = 500;
  };

  nix.settings = {
    # Build parallelism is capped in hosts/common/desktop.nix (max-jobs = 2,
    # cores = 4) alongside idle CPU/IO scheduling (modules/quality.nix) so
    # local compiles never saturate the desktop.

    # Avoid the 1 MiB default bottlenecking gigabit binary-cache downloads.
    download-buffer-size = 256 * 1024 * 1024;

    min-free = 1024 * 1024 * 1024;
    max-free = 8 * 1024 * 1024 * 1024;
  };

  services.journald.settings.Journal = {
    SystemMaxUse = "512M";
    SystemMaxFileSize = "64M";
    MaxRetentionSec = "1month";
  };

  powerManagement.cpuFreqGovernor = lib.mkIf (isMax || isPassive) (
    if isPassive then "schedutil" else "performance"
  );

  boot.kernelParams = [ "zswap.enabled=0" ] ++ lib.optional isPassive "intel_pstate=passive";

  # Runtime EPP switching (the bar's power-profile button): performance →
  # performance, balanced → balance_performance, power-saver → power. The
  # choice persists across reboots in /var/lib/power-profiles-daemon.
  services.power-profiles-daemon.enable = usesPPD;

  # RAPL package limits at boot. The sustained limit (PL1) is the one the CPU
  # reports as its own rating, so no part number or wattage is written in
  # this public repo. A machine-local /var/lib/dots/cpu-power-limit.env
  # (PL1_WATTS=…, PL2_WATTS=…) overrides PL1 and is the only source of PL2;
  # without it the boost limit stays as the firmware set it.
  systemd.services.cpu-power-limit = {
    description = "Set RAPL package power limits";
    wantedBy = [ "multi-user.target" ];
    # writes sysfs, so no ProtectKernelTunables; everything else is shut
    serviceConfig = import ../lib/hardening.nix // {
      Type = "oneshot";
      RemainAfterExit = true;
      PrivateNetwork = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = false;
      RestrictAddressFamilies = [ "AF_UNIX" ];
      EnvironmentFile = "-/var/lib/dots/cpu-power-limit.env";
    };
    script = ''
      for d in /sys/class/powercap/intel-rapl:0 /sys/class/powercap/intel-rapl-mmio:0; do
        [ -d "$d" ] || continue
        if [ -n "''${PL1_WATTS:-}" ]; then
          if [[ "$PL1_WATTS" =~ ^[0-9]+$ ]]; then
            pl1=$((PL1_WATTS * 1000000))
          else
            echo "cpu-power-limit: ignoring non-numeric PL1_WATTS" >&2
            pl1=0
          fi
        else
          pl1=$(cat "$d/constraint_0_max_power_uw" 2>/dev/null || echo 0)
        fi
        if [[ "$pl1" =~ ^[0-9]+$ ]] && [ "$pl1" -gt 0 ] && [ -w "$d/constraint_0_power_limit_uw" ]; then
          echo "$pl1" > "$d/constraint_0_power_limit_uw"
        fi
        if [ -n "''${PL2_WATTS:-}" ] && [ -w "$d/constraint_1_power_limit_uw" ]; then
          if [[ "$PL2_WATTS" =~ ^[0-9]+$ ]]; then
            echo $((PL2_WATTS * 1000000)) > "$d/constraint_1_power_limit_uw"
          else
            echo "cpu-power-limit: ignoring non-numeric PL2_WATTS" >&2
          fi
        fi
      done
      exit 0
    '';
  };

  # Use nixpkgs' stock linuxPackages so prebuilt binary kernels
  # (where kernel.src is null) don't fail evaluating kernel-tree userspace tools.
  environment.systemPackages = [
    pkgs.linuxPackages.cpupower
  ]
  ++ lib.optional pkgs.stdenv.hostPlatform.isx86_64 pkgs.linuxPackages.turbostat;
}
