{
  lib,
  pkgs,
  bazarrData ? "/var/lib/bazarr",
  bazarrUrl ? "http://127.0.0.1:6767",
  sonarrConfig ? "/var/lib/sonarr/.config/NzbDrone/config.xml",
  radarrConfig ? "/var/lib/radarr/.config/Radarr/config.xml",
}:

let
  # Profile 1 (default): English only.
  # Profile 2 (opt-in per show/movie): English + French.
  languageProfiles = builtins.toJSON [
    {
      profileId = 1;
      name = "English";
      cutoff = null;
      items = [
        {
          id = 1;
          language = "en";
          hi = "False";
          forced = "False";
          audio_exclude = "False";
          audio_only_include = "False";
        }
      ];
      mustContain = [ ];
      mustNotContain = [ ];
      originalFormat = null;
      tag = null;
    }
    {
      profileId = 2;
      name = "English + French";
      cutoff = null;
      items = [
        {
          id = 1;
          language = "en";
          hi = "False";
          forced = "False";
          audio_exclude = "False";
          audio_only_include = "False";
        }
        {
          id = 2;
          language = "fr";
          hi = "False";
          forced = "False";
          audio_exclude = "False";
          audio_only_include = "False";
        }
      ];
      mustContain = [ ];
      mustNotContain = [ ];
      originalFormat = null;
      tag = null;
    }
  ];

  # Bazarr 1.6.2's subsyncer writes to a fixed `<name>.synced.srt`, then
  # deletes the subtitle and renames the result over it. Two searches that
  # reach the same episode at once (the scheduled one and one started from
  # the web UI) race on those names: one deletes the other's finished
  # subtitle, which is lost until the next search. A per-run temp name and an
  # atomic os.replace remove the race; a failed run cleans up its temp file.
  # --replace-fail stops the build if upstream changes these lines.
  package = pkgs.bazarr.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace bazarr/subtitles/tools/subsyncer.py \
        --replace-fail \
          "self.srtout = f'{os.path.splitext(self.srtin)[0]}.synced{extension}'" \
          "self.srtout = f'{os.path.splitext(self.srtin)[0]}.synced.{os.getpid()}-{id(self)}{extension}'" \
        --replace-fail "os.remove(self.srtin)" "pass" \
        --replace-fail "os.rename(self.srtout, self.srtin)" "os.replace(self.srtout, self.srtin)" \
        --replace-fail \
          "f'BAZARR an exception occurs during the synchronization process for this subtitle file: {self.srtin}')" \
          "f'BAZARR an exception occurs during the synchronization process for this subtitle file: {self.srtin}')
                  srtout = getattr(self, 'srtout', None)
                  if srtout and os.path.isfile(srtout):
                      os.remove(srtout)"
    '';
  });

  # The language profile lives in Bazarr's database and the *arr API keys in
  # their own config.xml, so neither can be a Nix setting. This posts them to
  # Bazarr's API. Keys go through files and stdin, never the command line.
  setup = pkgs.writeShellApplication {
    name = "bazarr-setup";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnugrep
      yq-go
    ];
    text = ''
      cfg=${bazarrData}/config/config.yaml
      for _ in $(seq 60); do
        [ -s "$cfg" ] && break
        sleep 2
      done
      key=$(yq -r '.auth.apikey' "$cfg")
      [ -n "$key" ] && [ "$key" != null ] || { echo "no Bazarr API key in $cfg" >&2; exit 1; }

      api() {
        curl -sf --max-time 30 --retry 30 --retry-connrefused --retry-delay 2 \
          -H @- "$@" <<<"X-API-KEY: $key"
      }

      # wait until Bazarr answers
      api -o /dev/null "${bazarrUrl}/api/system/status"

      # `bazarr-setup search`: start the missing-subtitle searches now
      # instead of at Bazarr's next 6-hourly run
      if [ "''${1:-}" = search ]; then
        # clear provider pauses first: Bazarr pauses a provider for 12 h after
        # a failed login and keeps that across restarts, so a corrected login
        # would otherwise wait it out. Runs only on start-up or by hand.
        api -o /dev/null -X POST --data-urlencode action=reset "${bazarrUrl}/api/providers"
        for task in wanted_search_missing_subtitles_series wanted_search_missing_subtitles_movies; do
          api -o /dev/null -X POST "${bazarrUrl}/api/system/tasks?taskid=$task"
        done
        echo "Bazarr: missing-subtitle searches started"
        exit 0
      fi

      # Saving settings makes Bazarr reconnect to the *arrs before it replies,
      # which can take minutes: post once, without retries (a retried POST
      # that times out each time outlasted the unit's 5-minute timeout). The
      # setting is the same every run, so a miss is fixed at the next start.
      rc=0
      curl -sf -o /dev/null --max-time 60 -H @- -X POST \
        --data-urlencode "languages-enabled=en" \
        --data-urlencode "languages-enabled=fr" \
        --data-urlencode ${lib.escapeShellArg "languages-profiles=${languageProfiles}"} \
        "${bazarrUrl}/api/system/settings" <<<"X-API-KEY: $key" || rc=$?
      case $rc in
        0) ;;
        28) echo "Bazarr: no reply to the language settings in time; they apply at the next run" >&2 ;;
        *)
          echo "Bazarr refused the language settings (curl exit $rc)" >&2
          exit 1
          ;;
      esac

      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      for app in sonarr radarr; do
        conf=${sonarrConfig}
        [ "$app" = radarr ] && conf=${radarrConfig}
        if ! [ -r "$conf" ] || ! appkey=$(grep -oP '(?<=<ApiKey>)[^<]+' "$conf"); then
          echo "$app: no API key yet, skipping" >&2
          continue
        fi
        saved=$(yq -r ".$app.apikey" "$cfg")
        if [ "$saved" = "$appkey" ]; then
          echo "$app: API key already set"
          continue
        fi
        printf '%s' "$appkey" >"$dir/$app"
        # Bazarr saves the key, then reconnects to the *arr before replying,
        # which can take long. Post once (a retry would resend it) and check
        # the saved value instead of waiting on the reply.
        curl -s -o /dev/null --max-time 15 -H @- -X POST \
          --data-urlencode "settings-$app-apikey@$dir/$app" \
          "${bazarrUrl}/api/system/settings" <<<"X-API-KEY: $key" || true
        saved=$(yq -r ".$app.apikey" "$cfg")
        if [ "$saved" = "$appkey" ]; then
          echo "$app: API key saved"
        else
          echo "$app: API key did not save" >&2
          exit 1
        fi
      done

      # pick up the libraries now instead of at the next daily sync
      for task in update_series update_movies; do
        api -o /dev/null -X POST "${bazarrUrl}/api/system/tasks?taskid=$task" || true
      done
      echo "Bazarr: language profiles set, sync started"
    '';
  };
in
{
  inherit package setup;
}
