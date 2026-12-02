{
  config,
  lib,
  pkgs,
  ...
}:

let
  sonarrData = "/var/lib/sonarr/.config/NzbDrone";
  radarrData = "/var/lib/radarr/.config/Radarr";
  prowlarrData = "/var/lib/prowlarr";

  prowlarrDb = "${prowlarrData}/prowlarr.db";
  sonarrDb = "${sonarrData}/sonarr.db";
  radarrDb = "${radarrData}/radarr.db";
  arrDbs = "${prowlarrDb} ${sonarrDb} ${radarrDb}";

  sonarrUrl = "http://127.0.0.1:8989";
  radarrUrl = "http://127.0.0.1:7878";
  prowlarrUrl = "http://${config.vpnNamespaces.wg.namespaceAddress}:9696";

  batchSize = 25;

  # Root only to traverse and drop to each DB's owner (three different users);
  # sandboxed to their state dirs and localhost. recover additionally enters
  # the wg netns.
  stateDirs = [
    "-/var/lib/sonarr"
    "-/var/lib/radarr"
    "-/var/lib/private/prowlarr" # DynamicUser; created when Prowlarr starts
  ];
  sandbox = import ../lib/hardening.nix // {
    ProtectSystem = "strict";
    ReadWritePaths = stateDirs;
    CapabilityBoundingSet = [
      "CAP_DAC_READ_SEARCH"
      "CAP_SETUID"
      "CAP_SETGID"
    ];
  };
  # ip netns exec: setns into wg, a private mount namespace and a fresh /sys
  netnsSandbox = sandbox // {
    CapabilityBoundingSet = sandbox.CapabilityBoundingSet ++ [ "CAP_SYS_ADMIN" ];
    RestrictNamespaces = [
      "net"
      "mnt"
    ];
    ProtectKernelTunables = false;
  };

  blockedSql = "select count(*) from IndexerStatus where datetime(DisabledTill) > datetime('now');";

  resetIndexerStatus = pkgs.writeShellApplication {
    name = "arr-reset-indexer-status";
    runtimeInputs = with pkgs; [
      coreutils
      sqlite
      util-linux
    ];
    text = ''
      for db in ${arrDbs}; do
        [ -f "$db" ] || continue
        uid=$(stat -c %u "$db")
        gid=$(stat -c %g "$db")
        # Run as the DB owner so WAL/SHM files never become root-owned; cd first
        # while still root so DynamicUser DBs behind 0700 /var/lib/private stay reachable.
        (
          cd "$(dirname -- "$db")" &&
            setpriv --reuid="$uid" --regid="$gid" --clear-groups \
              sqlite3 -cmd '.timeout 5000' "$(basename -- "$db")" "delete from IndexerStatus;"
        ) || true
      done
    '';
  };

  recoverIndexers = pkgs.writeShellApplication {
    name = "arr-recover-indexers";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnugrep
      iproute2
      sqlite
      util-linux
    ];
    text = ''
      blocked=0
      for db in ${arrDbs}; do
        [ -f "$db" ] || continue
        uid=$(stat -c %u "$db")
        gid=$(stat -c %g "$db")
        n=$(
          cd "$(dirname -- "$db")" &&
            setpriv --reuid="$uid" --regid="$gid" --clear-groups \
              sqlite3 -cmd '.timeout 5000' "$(basename -- "$db")" "${blockedSql}"
        ) || continue
        blocked=$((blocked + n))
      done

      if [ "$blocked" -gt 0 ]; then
        if ip netns exec wg curl -s -o /dev/null --max-time 15 https://indexers.prowlarr.com/; then
          ${lib.getExe resetIndexerStatus}
          echo "cleared backoff on $blocked indexers"
        else
          echo "$blocked indexers in backoff, wg namespace still can't reach out; leaving them"
        fi
      fi

      health() {
        key=$(grep -oP '(?<=<ApiKey>)[^<]+' "$2") || return 0
        curl -sf --max-time 10 -X POST \
          -H @- <<<"X-Api-Key: $key" -H "Content-Type: application/json" \
          -d '{"name":"CheckHealth"}' "$1/command" >/dev/null || true
      }

      health ${prowlarrUrl}/api/v1 ${prowlarrData}/config.xml
      health ${sonarrUrl}/api/v3 ${sonarrData}/config.xml
      health ${radarrUrl}/api/v3 ${radarrData}/config.xml
    '';
  };

  backlogSearch = pkgs.writeShellApplication {
    name = "arr-backlog-search";
    runtimeInputs = with pkgs; [
      curl
      gnugrep
      jq
    ];
    text = ''
      search() {
        app=$1
        url=$2
        cfg=$3
        cmd=$4
        field=$5

        [ -f "$cfg" ] || return 0
        key=$(grep -oP '(?<=<ApiKey>)[^<]+' "$cfg") || return 0

        ids=$(curl -sf --max-time 60 -H @- <<<"X-Api-Key: $key" \
          "$url/api/v3/wanted/missing?pageSize=${toString batchSize}&sortDirection=descending&monitored=true" \
          | jq -c '[(.records // [])[].id]') || return 0

        [ -n "$ids" ] && [ "$ids" != "[]" ] || return 0

        curl -sf --max-time 60 -X POST \
          -H @- <<<"X-Api-Key: $key" -H "Content-Type: application/json" \
          -d "{\"name\":\"$cmd\",\"$field\":$ids}" \
          "$url/api/v3/command" >/dev/null || return 0

        echo "$app: dispatched search for $(jq length <<<"$ids") items"
      }

      search sonarr ${sonarrUrl} ${sonarrData}/config.xml EpisodeSearch episodeIds
      search radarr ${radarrUrl} ${radarrData}/config.xml MoviesSearch movieIds
    '';
  };

  arrStatus = pkgs.writeShellApplication {
    name = "arr-status";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnugrep
      jq
      sqlite
      util-linux
    ];
    text = ''
      [ "$(id -u)" -eq 0 ] || exec /run/wrappers/bin/sudo "$0" "$@"

      report() {
        name=$1
        url=$2
        cfg=$3
        api=$4
        db=$5

        if [ ! -r "$cfg" ]; then
          echo "$name: cannot read config (try sudo)"
          return 0
        fi

        key=$(grep -oP '(?<=<ApiKey>)[^<]+' "$cfg") || {
          echo "$name: no API key in $cfg"
          return 0
        }

        echo "== $name =="
        curl -sf --max-time 10 -H @- <<<"X-Api-Key: $key" "$url/$api/indexer" \
          | jq -r '.[] | "  \(.id) \(.name)  enabled=\(.enable // "-")  rss=\(.enableRss // "-") auto=\(.enableAutomaticSearch // "-") interactive=\(.enableInteractiveSearch // "-")"' \
          || echo "  unreachable"

        if [ -f "$db" ]; then
          uid=$(stat -c %u "$db")
          gid=$(stat -c %g "$db")
          if out=$(
            cd "$(dirname -- "$db")" &&
              setpriv --reuid="$uid" --regid="$gid" --clear-groups \
                sqlite3 -cmd '.timeout 5000' -readonly "$(basename -- "$db")" \
                "select '  BACKOFF id=' || ProviderId || ' till=' || DisabledTill || ' level=' || EscalationLevel from IndexerStatus where datetime(DisabledTill) > datetime('now');"
          ); then
            if [ -n "$out" ]; then
              printf '%s\n' "$out"
            else
              echo "  no backoff"
            fi
          else
            echo "  db unreadable"
          fi
        else
          echo "  no database"
        fi
        echo
      }

      report prowlarr ${prowlarrUrl} ${prowlarrData}/config.xml api/v1 ${prowlarrDb}
      report sonarr ${sonarrUrl} ${sonarrData}/config.xml api/v3 ${sonarrDb}
      report radarr ${radarrUrl} ${radarrData}/config.xml api/v3 ${radarrDb}
    '';
  };
in
{
  systemd.services.arr-reset-indexer-status = {
    description = "Clear stale indexer failure backoff before the *arrs start";
    wantedBy = [ "multi-user.target" ];
    after = [ "wg.service" ];
    before = [
      "prowlarr.service"
      "sonarr.service"
      "radarr.service"
    ];
    serviceConfig = sandbox // {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe resetIndexerStatus}";
    };
  };

  systemd.services.arr-backlog-search = {
    description = "Search a batch of wanted/missing items";
    after = [
      "sonarr.service"
      "radarr.service"
    ];
    serviceConfig = sandbox // {
      Type = "oneshot";
      ExecStart = "${lib.getExe backlogSearch}";
      # read-only: only reads config.xml and talks to the APIs
      ReadWritePaths = [ ];
      CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
    };
  };

  systemd.timers.arr-backlog-search = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "2h";
      Persistent = true;
    };
  };

  systemd.services.arr-recover-indexers = {
    description = "Clear *arr indexer backoff once the VPN path works again";
    after = [ "wg-resolv-options.service" ];
    serviceConfig = netnsSandbox // {
      Type = "oneshot";
      ExecStart = "${lib.getExe recoverIndexers}";
    };
  };

  systemd.timers.arr-recover-indexers = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "10min";
      OnUnitActiveSec = "15min";
    };
  };

  systemd.services.sonarr.after = [ "arr-reset-indexer-status.service" ];
  systemd.services.radarr.after = [ "arr-reset-indexer-status.service" ];

  environment.systemPackages = [ arrStatus ];
}
