STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dots/voxtype"
WAV="$STATE/capture.wav"
PIDF="$STATE/rec.pid"
TXPID="$STATE/transcribe.pid" # the stop_rec that owns phase=transcribing
PHASE="$STATE/phase"
MODELF="$STATE/model"
MODELDIR="${VOXTYPE_MODEL_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models}"

mkdir -p "$STATE"

whisper_bin() {
    local b
    for b in whisper-cli whisper-cpp main; do
        if command -v "$b" >/dev/null 2>&1; then printf '%s' "$b"; return 0; fi
    done
    return 1
}

current_model() {
    if [ -s "$MODELF" ] && [ -f "$(cat "$MODELF")" ]; then
        cat "$MODELF"
        return 0
    fi
    [ -d "$MODELDIR" ] || return 0
    find "$MODELDIR" -maxdepth 1 -name 'ggml-*.bin' 2>/dev/null | sort | head -1
}

model_label() {
    local m
    m=$(current_model) || true
    if [ -n "$m" ]; then basename "$m" .bin | sed 's/^ggml-//'; else printf 'none'; fi
}

set_phase() { printf '%s' "$1" >"$PHASE"; }

rec_alive() {
    local pid comm
    pid=$(cat "$PIDF" 2>/dev/null) || return 1
    [[ $pid =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    comm=$(cat "/proc/$pid/comm" 2>/dev/null) || return 1
    [ "$comm" = "pw-record" ]
}

# pw-record finalises the WAV header on exit; wait for that (up to 3 s)
# instead of guessing, or whisper reads a truncated file
stop_pid() {
    local pid="$1" i=0 comm
    [[ $pid =~ ^[0-9]+$ ]] || return 0
    comm=$(cat "/proc/$pid/comm" 2>/dev/null) || return 0
    [ "$comm" = "pw-record" ] || return 0
    kill "$pid" 2>/dev/null || return 0
    while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 60 ]; do
        sleep 0.05
        i=$((i + 1))
    done
}

get_phase() {
    local p="idle"
    [ -s "$PHASE" ] && p=$(cat "$PHASE")
    if [ "$p" = "recording" ] && ! rec_alive; then
        rm -f "$PIDF"
        set_phase idle
        p="idle"
    fi
    # a stop_rec that was killed (logout, OOM, whisper hung and got reaped)
    # never leaves "transcribing"; without this, toggle would ignore every
    # press from then on
    if [ "$p" = "transcribing" ]; then
        local tx comm
        tx=$(cat "$TXPID" 2>/dev/null) || tx=""
        comm=$( [ -n "$tx" ] && [[ $tx =~ ^[0-9]+$ ]] && cat "/proc/$tx/comm" 2>/dev/null || true )
        if [ -z "$tx" ] || ! [[ $tx =~ ^[0-9]+$ ]] || ! kill -0 "$tx" 2>/dev/null || [ -z "$comm" ]; then
            rm -f "$TXPID"
            set_phase idle
            p="idle"
        fi
    fi
    printf '%s' "$p"
}

emit_text() {
    local text="$1"
    [ -z "$text" ] && return 0
    if command -v wtype >/dev/null 2>&1; then
        wtype -- "$text" || true
    else
        printf '%s' "$text" | wl-copy || true
        notify-send -a voxtype "Copied to clipboard" "wtype not installed" 2>/dev/null || true
    fi
    return 0
}

start_rec() {
    if rec_alive; then stop_pid "$(cat "$PIDF")"; fi
    rm -f "$WAV"
    pw-record --rate 16000 --channels 1 --format s16 "$WAV" 9>&- &
    echo $! >"$PIDF"
    set_phase recording
}

stop_rec() {
    local pid model bin text
    pid=$(cat "$PIDF" 2>/dev/null) || pid=""
    if [ -n "$pid" ]; then stop_pid "$pid"; fi
    rm -f "$PIDF"
    printf '%s' "$$" >"$TXPID"
    set_phase transcribing

    model=$(current_model) || model=""
    bin=$(whisper_bin) || bin=""
    if [ -z "$bin" ]; then
        rm -f "$TXPID"
        set_phase idle
        notify-send -a voxtype "whisper not found" 2>/dev/null || true
        return 0
    fi
    if [ -z "$model" ]; then
        rm -f "$TXPID"
        set_phase idle
        notify-send -a voxtype "No model" "Put ggml-*.bin in $MODELDIR" 2>/dev/null || true
        return 0
    fi

    rm -f "$STATE/out.txt"
    timeout 180 "$bin" -m "$model" -f "$WAV" -nt -np -otxt -of "$STATE/out" >/dev/null 2>&1 || true
    text=$(cat "$STATE/out.txt" 2>/dev/null) || text=""
    text=$(printf '%s' "$text" | tr -s '[:space:]' ' ' | sed 's/^ *//; s/ *$//')
    rm -f "$TXPID"
    set_phase idle
    emit_text "$text"
}

json_escape() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/\\r}
    s=${s//$'\t'/\\t}
    printf '%s' "$s"
}

case "${1:-status}" in
    toggle | start | stop | set-model)
        exec 9>"$STATE/voxtype.lock"
        flock -w 10 9 || exit 1
        ;;
esac

phase=$(get_phase)

case "${1:-status}" in
    toggle)
        case "$phase" in
            recording)    stop_rec ;;
            transcribing) : ;;
            *)            start_rec ;;
        esac
        ;;
    start)
        [ "$phase" = idle ] && start_rec
        ;;
    stop)
        [ "$phase" = recording ] && stop_rec
        ;;
    model)
        model_label
        echo
        ;;
    models)
        [ -d "$MODELDIR" ] || exit 0
        find "$MODELDIR" -maxdepth 1 -name 'ggml-*.bin' 2>/dev/null | sort
        ;;
    set-model)
        printf '%s' "${2:-}" >"$MODELF"
        ;;
    status)
        case "$phase" in
            recording)    tip="Recording — press again to transcribe" ;;
            transcribing) tip="Transcribing…" ;;
            *)            tip="Idle ($(model_label))" ;;
        esac
        if printf '%s' "$*" | grep -q json; then
            printf '{"class":"%s","alt":"%s","tooltip":"%s"}\n' \
                "$(json_escape "$phase")" "$(json_escape "$phase")" "$(json_escape "$tip")"
        else
            printf '%s\n' "$phase"
        fi
        ;;
    *)
        exit 1
        ;;
esac
exit 0
