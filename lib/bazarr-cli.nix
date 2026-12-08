{
  pkgs,
  bazarrData ? "/var/lib/bazarr",
  bazarrUrl ? "http://127.0.0.1:6767",
}:

# CLI helper to inspect/assign Bazarr language profiles and trigger per-show
# or per-movie searches over loopback while keeping the web UI locked.
# Run with sudo so it can read Bazarr's API key from config.yaml.
pkgs.writeShellApplication {
  name = "dots-bazarr";
  runtimeInputs = with pkgs; [
    curl
    jq
    yq-go
  ];
  text = ''
    usage() {
      cat <<'EOF'
    usage: sudo dots-bazarr <command> [args...]

      profiles                           list configured language profiles
      list [series|movies] [filter]      list series or movies with IDs and profiles
      set <series|movie> <id> <profId>   assign a language profile ID to one item
      search <series|movie> <id>         trigger missing-subtitle search for one item
      search-all                         trigger missing-subtitle search for all items
    EOF
    }

    cmd="''${1:-help}"
    shift || true

    if [ "$cmd" = help ] || [ "$cmd" = -h ] || [ "$cmd" = --help ]; then
      usage
      exit 0
    fi

    cfg=${bazarrData}/config/config.yaml
    if ! [ -r "$cfg" ]; then
      echo "dots-bazarr: cannot read $cfg (run with sudo)" >&2
      exit 1
    fi
    key=$(yq -r '.auth.apikey' "$cfg")
    if [ -z "$key" ] || [ "$key" = null ]; then
      echo "dots-bazarr: no API key in $cfg" >&2
      exit 1
    fi

    api() {
      curl -fsS --max-time 30 -H @- "$@" <<<"X-API-KEY: $key"
    }

    case "$cmd" in
      profiles)
        api "${bazarrUrl}/api/system/languages/profiles" \
          | jq -r '.[] | "\(.profileId)\t\(.name)\t\([.items[].language] | join(","))"'
        ;;
      list)
        kind="''${1:-series}"
        filter="''${2:-}"
        case "$kind" in
          series)
            api "${bazarrUrl}/api/series" \
              | jq -r --arg q "$filter" '
                  .data[]
                  | select($q == "" or (.title | test($q; "i")))
                  | "\(.sonarrSeriesId)\tprofile=\(.profileId // "-")\t\(.title)"'
            ;;
          movies)
            api "${bazarrUrl}/api/movies" \
              | jq -r --arg q "$filter" '
                  .data[]
                  | select($q == "" or (.title | test($q; "i")))
                  | "\(.radarrId)\tprofile=\(.profileId // "-")\t\(.title)"'
            ;;
          *)
            echo "dots-bazarr: expected 'series' or 'movies', got '$kind'" >&2
            exit 2
            ;;
        esac
        ;;
      set)
        kind="''${1:-}"
        id="''${2:-}"
        prof="''${3:-}"
        if ! [[ "$id" =~ ^[0-9]+$ ]] || ! [[ "$prof" =~ ^[0-9]+$ ]]; then
          echo "usage: sudo dots-bazarr set <series|movie> <numeric-id> <profile-id>" >&2
          exit 2
        fi
        case "$kind" in
          series)
            api -X POST -F "seriesid=$id" -F "profileid=$prof" "${bazarrUrl}/api/series" >/dev/null
            echo "dots-bazarr: series $id -> profile $prof"
            ;;
          movie|movies)
            api -X POST -F "radarrid=$id" -F "profileid=$prof" "${bazarrUrl}/api/movies" >/dev/null
            echo "dots-bazarr: movie $id -> profile $prof"
            ;;
          *)
            echo "dots-bazarr: expected 'series' or 'movie', got '$kind'" >&2
            exit 2
            ;;
        esac
        ;;
      search)
        kind="''${1:-}"
        id="''${2:-}"
        if ! [[ "$id" =~ ^[0-9]+$ ]]; then
          echo "usage: sudo dots-bazarr search <series|movie> <numeric-id>" >&2
          exit 2
        fi
        case "$kind" in
          series)
            api -X PATCH -F "seriesid=$id" -F "action=search-missing" "${bazarrUrl}/api/series" >/dev/null
            echo "dots-bazarr: missing-subtitle search started for series $id"
            ;;
          movie|movies)
            api -X PATCH -F "radarrid=$id" -F "action=search-missing" "${bazarrUrl}/api/movies" >/dev/null
            echo "dots-bazarr: missing-subtitle search started for movie $id"
            ;;
          *)
            echo "dots-bazarr: expected 'series' or 'movie', got '$kind'" >&2
            exit 2
            ;;
        esac
        ;;
      search-all)
        api -o /dev/null -X POST --data-urlencode action=reset "${bazarrUrl}/api/providers"
        for task in wanted_search_missing_subtitles_series wanted_search_missing_subtitles_movies; do
          api -o /dev/null -X POST "${bazarrUrl}/api/system/tasks?taskid=$task"
        done
        echo "dots-bazarr: missing-subtitle searches started for all series and movies"
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  '';
}
