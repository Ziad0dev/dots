# dots-daw: fast, low-latency Wine + WineASIO + DXVK + Yabridge helper for
# running FL Studio and Windows VSTs on PipeWire-JACK.

PREFIX_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/dots-daw"

usage() {
    cat <<'EOF'
usage: dots-daw <command> [args...]

  init <name>               create a tuned 64-bit prefix (vcrun2019, corefonts, dxvk, wineasio)
                            e.g. `dots-daw init fl`
  run <name> <exe> [args]   launch an installer or DAW with fsync + DXVK + pw-jack (128/48k)
  launch fl                 auto-locate and launch FL Studio from its prefix
  vst-sync [dir]            add a Windows VST2/VST3 folder to yabridge and sync bridges
  status                    show prefixes, PipeWire-JACK, and yabridge status
EOF
}

valid_name() {
    if [[ ! "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        echo "dots-daw: invalid prefix name '$1'" >&2
        exit 2
    fi
}

prefix_env() {
    local name="$1"
    valid_name "$name"
    export WINEPREFIX="$PREFIX_ROOT/$name"
    export WINEARCH=win64
    export WINEFSYNC=1
    export WINEESYNC=1
    export WINEDEBUG="${WINEDEBUG:--all}"
    export PIPEWIRE_LATENCY="${DOTS_DAW_LATENCY:-128/48000}"
    if [ -n "${DOTS_DAW_WINEASIO_DIR:-}" ]; then
        export WINEDLLPATH="${DOTS_DAW_WINEASIO_DIR}${WINEDLLPATH:+:${WINEDLLPATH}}"
    fi
}

cmd_init() {
    local name="${1:-}"
    [ -n "$name" ] || { usage >&2; exit 2; }
    prefix_env "$name"
    mkdir -p -- "$WINEPREFIX"

    echo "dots-daw: [1/4] creating win64 prefix at $WINEPREFIX..."
    WINEDLLOVERRIDES="mscoree,mshtml=" wineboot -u
    wineserver -w

    echo "dots-daw: [2/4] installing vcrun2019 and dxvk..."
    winetricks -q vcrun2019 dxvk

    echo "dots-daw: [3/4] installing corefonts (takes ~1-2 min on first run, cached after)..."
    winetricks -q corefonts

    echo "dots-daw: [4/4] registering WineASIO..."
    pw-jack wine regsvr32 /s wineasio64.dll
    wineserver -w

    cat <<EOF

Prefix '$name' is ready at $WINEPREFIX.
Install your DAW with:
  dots-daw run $name /path/to/installer.exe
Inside the DAW's audio settings, choose WineASIO (PipeWire-JACK, 128 samples @ 48 kHz).
EOF
}

cmd_run() {
    local name="${1:-}"
    shift || true
    [ -n "$name" ] && [ $# -ge 1 ] || { usage >&2; exit 2; }
    prefix_env "$name"
    if [ ! -d "$WINEPREFIX" ]; then
        echo "dots-daw: prefix '$name' does not exist — run: dots-daw init $name" >&2
        exit 1
    fi
    exec pw-jack wine "$@"
}

cmd_launch() {
    local app="${1:-}"
    shift || true
    [ -n "$app" ] || { usage >&2; exit 2; }
    prefix_env "$app"
    if [ ! -d "$WINEPREFIX" ]; then
        echo "dots-daw: prefix '$app' does not exist — run: dots-daw init $app" >&2
        exit 1
    fi

    local exe=""
    case "$app" in
        fl)
            if [ -d "$WINEPREFIX/drive_c/Program Files/Image-Line" ]; then
                exe="$(find "$WINEPREFIX/drive_c/Program Files/Image-Line" -maxdepth 2 -type f -name 'FL64.exe' | sort -V | tail -n 1 || true)"
            fi
            ;;
        *)
            echo "dots-daw: unknown launcher '$app' (expected 'fl')" >&2
            exit 2
            ;;
    esac

    if [ -z "$exe" ]; then
        echo "dots-daw: could not find installed executable for '$app' in $WINEPREFIX" >&2
        exit 1
    fi
    exec pw-jack wine "$exe" "$@"
}

cmd_vst_sync() {
    local dir="${1:-}"
    if [ -n "$dir" ]; then
        yabridgectl add -- "$dir"
    fi
    yabridgectl sync --prune
    yabridgectl status
}

cmd_status() {
    echo "Prefixes in $PREFIX_ROOT:"
    if [ -d "$PREFIX_ROOT" ]; then
        find "$PREFIX_ROOT" -mindepth 1 -maxdepth 1 -type d -printf '  %f\n' | sort
    else
        echo "  (none yet — run: dots-daw init fl)"
    fi
    echo
    echo "Yabridge:"
    yabridgectl status 2>/dev/null || echo "  (no plugin directories added yet)"
}

case "${1:-help}" in
    init)     shift; cmd_init "$@" ;;
    run)      shift; cmd_run "$@" ;;
    launch)   shift; cmd_launch "$@" ;;
    vst-sync) shift; cmd_vst_sync "$@" ;;
    status)   cmd_status ;;
    -h|--help|help) usage ;;
    *) usage >&2; exit 2 ;;
esac
