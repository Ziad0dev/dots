# Offsite non-sensitive media backup via rclone (home/cloud-backup.nix).
# Uses `rclone copy` (non-destructive) so an accidental local delete or an
# unmounted drive can never wipe the remote copy.

REMOTE="${DOTS_CLOUD_REMOTE:-gdrive}"
DEST="${DOTS_CLOUD_DEST:-dots-backup}"
BWLIMIT="${DOTS_CLOUD_BWLIMIT:-20M}"
MIN_FREE_GIB="${DOTS_CLOUD_MIN_FREE_GIB:-250}"
RCLONE_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/rclone/rclone.conf"
CLIENT_ID_FILE="${DOTS_CLOUD_CLIENT_ID_FILE:-/run/secrets/rclone-gdrive-client-id}"
CLIENT_SECRET_FILE="${DOTS_CLOUD_CLIENT_SECRET_FILE:-/run/secrets/rclone-gdrive-client-secret}"
LOCK_DIR="${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/dots}"
LOCK_FILE="${LOCK_DIR}/cloud-backup.lock"

# Sources come from DOTS_CLOUD_SOURCES (newline-separated, set by home/cloud-backup.nix).
mapfile -t SOURCES < <(printf '%s\n' "${DOTS_CLOUD_SOURCES:-/mnt/media/music
/mnt/media/playlists
/mnt/media/wallpapers
/mnt/media/books
/mnt/media/bookD
/mnt/media/callib
/mnt/media/papers
/mnt/media/images}" | grep -v '^[[:space:]]*$')

die() {
    printf 'dots-cloud-backup: %s\n' "$1" >&2
    exit 1
}

check_quota() {
    [[ "$MIN_FREE_GIB" =~ ^[0-9]+$ ]] || return 0
    [ "$MIN_FREE_GIB" -gt 0 ] || return 0
    local free_bytes floor_bytes
    # Fail open if the remote does not support `rclone about` or omits `.free`.
    free_bytes=$(rclone about --json "${REMOTE}:" 2>/dev/null | jq -r '.free // empty' || true)
    [[ "$free_bytes" =~ ^[0-9]+$ ]] || return 0
    floor_bytes=$((MIN_FREE_GIB * 1073741824))
    if [ "$free_bytes" -lt "$floor_bytes" ]; then
        printf 'dots-cloud-backup: remote %s: has %d GiB free (< %d GiB reserve); stopping\n' \
            "$REMOTE" "$((free_bytes / 1073741824))" "$MIN_FREE_GIB" >&2
        return 1
    fi
    return 0
}

require_remote() {
    if [ ! -s "$RCLONE_CONF" ]; then
        die "no rclone config at $RCLONE_CONF — run: rclone config (create a '$REMOTE' remote)"
    fi
    if ! rclone listremotes 2>/dev/null | grep -qxF "${REMOTE}:"; then
        die "rclone remote '$REMOTE:' not found — run: rclone config"
    fi
}

# Returns 0 if the remote is not Google Drive or already has its own OAuth client_id.
has_custom_client_id() {
    rclone config dump 2>/dev/null \
        | jq -e --arg r "$REMOTE" '.[$r].type != "drive" or ((.[$r].client_id // "") | length > 0)' >/dev/null 2>&1
}

# Returns 0 if both sops-decrypted OAuth secret files are readable and non-empty.
has_sops_client_files() {
    [ -r "$CLIENT_ID_FILE" ] && [ -s "$CLIENT_ID_FILE" ] \
        && [ -r "$CLIENT_SECRET_FILE" ] && [ -s "$CLIENT_SECRET_FILE" ]
}

# Atomically updates client_id/client_secret in [$REMOTE] inside $RCLONE_CONF.
# Reads credentials either from two file paths (args 1 & 2) or two lines on stdin,
# so secrets never appear in argv or process environment. Only rewrites on change.
update_rclone_oauth() {
    python3 -I -c '
import os
import sys
import tempfile

conf_path, remote = sys.argv[1], sys.argv[2]
if len(sys.argv) == 5:
    with open(sys.argv[3], "r", encoding="utf-8") as f:
        client_id = f.read().strip()
    with open(sys.argv[4], "r", encoding="utf-8") as f:
        client_secret = f.read().strip()
else:
    lines = sys.stdin.read().splitlines()
    client_id = lines[0].strip() if len(lines) >= 1 else ""
    client_secret = lines[1].strip() if len(lines) >= 2 else ""

if not client_id or not client_secret or "\n" in client_id or "\n" in client_secret:
    sys.exit("dots-cloud-backup: empty or invalid client_id/client_secret")

with open(conf_path, "r", encoding="utf-8") as f:
    src = f.read().splitlines(keepends=True)

header = f"[{remote}]"
out = []
in_section = False
found = False
wrote_id = False
wrote_secret = False
changed = False

def flush_missing():
    global wrote_id, wrote_secret, changed
    if out and not out[-1].endswith("\n"):
        out[-1] += "\n"
    if not wrote_id:
        out.append(f"client_id = {client_id}\n")
        wrote_id = True
        changed = True
    if not wrote_secret:
        out.append(f"client_secret = {client_secret}\n")
        wrote_secret = True
        changed = True

for line in src:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_section:
            flush_missing()
            in_section = False
        if stripped == header:
            in_section = True
            found = True
        out.append(line)
        continue
    if in_section and "=" in stripped:
        key, val = stripped.split("=", 1)
        key = key.strip()
        val = val.strip()
        if key == "client_id":
            if val != client_id:
                changed = True
            out.append(f"client_id = {client_id}\n")
            wrote_id = True
            continue
        if key == "client_secret":
            if val != client_secret:
                changed = True
            out.append(f"client_secret = {client_secret}\n")
            wrote_secret = True
            continue
    out.append(line)

if in_section:
    flush_missing()

if not found:
    sys.exit(f"dots-cloud-backup: remote [{remote}] not found in {conf_path}")

if not changed:
    sys.exit(0)

target_path = os.path.realpath(conf_path)
parent = os.path.dirname(target_path)
fd, tmp_path = tempfile.mkstemp(prefix=".rclone.conf.", dir=parent)
try:
    os.chmod(tmp_path, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.writelines(out)
    os.replace(tmp_path, target_path)
except Exception:
    os.unlink(tmp_path)
    raise
' "$RCLONE_CONF" "$REMOTE" "$@"
}

# Syncs sops-decrypted OAuth client_id/client_secret into rclone.conf when present.
sync_sops_client() {
    if has_sops_client_files && [ -s "$RCLONE_CONF" ] \
        && rclone listremotes 2>/dev/null | grep -qxF "${REMOTE}:"; then
        update_rclone_oauth "$CLIENT_ID_FILE" "$CLIENT_SECRET_FILE"
    fi
}

cmd_set_client() {
    require_remote
    local json_file="${1:-}" client_id="" client_secret=""

    if [ -n "$json_file" ]; then
        [ -r "$json_file" ] || die "cannot read OAuth JSON file: $json_file"
        client_id=$(jq -r '.installed.client_id // .web.client_id // empty' -- "$json_file")
        client_secret=$(jq -r '.installed.client_secret // .web.client_secret // empty' -- "$json_file")
        if [ -z "$client_id" ] || [ -z "$client_secret" ]; then
            die "missing client_id or client_secret in $json_file (expected Google Cloud Desktop OAuth JSON)"
        fi
        printf '%s\n%s\n' "$client_id" "$client_secret" | update_rclone_oauth
    elif has_sops_client_files; then
        update_rclone_oauth "$CLIENT_ID_FILE" "$CLIENT_SECRET_FILE"
    else
        printf 'Google OAuth client_id: ' >&2
        IFS= read -r client_id
        printf 'Google OAuth client_secret (hidden): ' >&2
        IFS= read -rs client_secret
        printf '\n' >&2
        if [ -z "$client_id" ] || [ -z "$client_secret" ]; then
            die "both client_id and client_secret are required"
        fi
        printf '%s\n%s\n' "$client_id" "$client_secret" | update_rclone_oauth
    fi

    # Clear any token issued under a previous client_id so reconnect always
    # fetches a fresh token bound to the new OAuth client instead of keeping a
    # stale one that fails with unauthorized_client when it expires.
    rclone config update "$REMOTE" token "" --non-interactive >/dev/null 2>&1 || true

    printf 'Updated [%s] OAuth client_id/client_secret in %s.\n' "$REMOTE" "$RCLONE_CONF"
    printf 'Re-authorizing %s: with the new OAuth client...\n' "$REMOTE"
    rclone config reconnect "${REMOTE}:"
}

run_backup() {
    local dry="${1:-0}"
    require_remote

    mkdir -p "$LOCK_DIR"
    exec 9>"$LOCK_FILE"
    if ! flock -n 9; then
        printf 'dots-cloud-backup: another run is already active\n' >&2
        exit 0
    fi

    sync_sops_client
    if ! has_custom_client_id; then
        printf "dots-cloud-backup: warning: remote '%s:' uses rclone's shared client_id — add rclone-gdrive-client-{id,secret} to sops or run: dots-cloud-backup set-client [client_secret.json]\n" "$REMOTE" >&2
    fi

    # Fail fast on broken OAuth or unreachable remote instead of grinding
    # through every file in a 1+ TiB tree and blowing up RAM.
    local probe_err
    if ! probe_err=$(rclone lsd --max-depth 1 "${REMOTE}:" 2>&1 >/dev/null); then
        printf '%s\n' "$probe_err" >&2
        if printf '%s' "$probe_err" | grep -qE 'SERVICE_DISABLED|accessNotConfigured'; then
            die "Google Drive API is disabled on this OAuth project — enable it via the URL above, then retry"
        elif printf '%s' "$probe_err" | grep -qE 'unauthorized_client|invalid_grant|couldn'\''t fetch token'; then
            die "OAuth token rejected for '${REMOTE}:' — run: dots-cloud-backup set-client"
        else
            die "cannot reach '${REMOTE}:' (check network/API status, or run: dots-cloud-backup set-client)"
        fi
    fi

    local -a common=(
        --use-mmap
        --max-backlog 10000
        --transfers 4
        --checkers 8
        --bwlimit "$BWLIMIT"
        --drive-stop-on-upload-limit
        --stats-one-line
        --stats 30s
        --exclude '*.part'
        --exclude '*.tmp'
        --exclude '*.aria2'
        --exclude '*.bak'
        --exclude '.Trash-*/**'
        --exclude 'Thumbs.db'
        --exclude '.DS_Store'
    )
    if [ "$dry" = 1 ]; then
        common+=(--dry-run -v)
    fi

    local src name rc=0
    for src in "${SOURCES[@]}"; do
        if ! check_quota; then
            break
        fi
        if [[ "$src" == /mnt/media/* ]] && ! mountpoint -q /mnt/media; then
            printf 'dots-cloud-backup: /mnt/media is not mounted; skipping %s\n' "$src" >&2
            continue
        fi
        if [ ! -d "$src" ]; then
            printf 'dots-cloud-backup: missing source %s; skipping\n' "$src" >&2
            continue
        fi
        name=$(basename -- "$src")
        printf '>> %s -> %s:%s/%s\n' "$src" "$REMOTE" "$DEST" "$name"
        if ! rclone copy "${common[@]}" -- "$src" "${REMOTE}:${DEST}/${name}"; then
            rc=1
        fi
    done
    return "$rc"
}

cmd_status() {
    printf 'remote: %s:%s (bwlimit %s)\n' "$REMOTE" "$DEST" "$BWLIMIT"
    if [ -s "$RCLONE_CONF" ] && rclone listremotes 2>/dev/null | grep -qxF "${REMOTE}:"; then
        sync_sops_client
        if has_sops_client_files; then
            printf 'oauth client: custom (sops)\n'
        elif has_custom_client_id; then
            printf 'oauth client: custom\n'
        else
            printf 'oauth client: shared (deprecated — add rclone-gdrive-client-{id,secret} to sops or run: dots-cloud-backup set-client [client_secret.json])\n'
        fi
        rclone about "${REMOTE}:" || true
    else
        printf 'status: not configured yet (run: rclone config and add remote "%s")\n' "$REMOTE"
    fi
    printf '\nsources:\n'
    local src
    for src in "${SOURCES[@]}"; do
        if [ -d "$src" ]; then
            du -sh -- "$src" 2>/dev/null || printf '  %s (unreadable)\n' "$src"
        else
            printf '  %s (missing)\n' "$src"
        fi
    done
}

case "${1:-run}" in
    run) run_backup 0 ;;
    dry-run) run_backup 1 ;;
    status) cmd_status ;;
    set-client) cmd_set_client "${2:-}" ;;
    -h | --help | help)
        printf 'usage: dots-cloud-backup [run|dry-run|status|set-client [client_secret.json]]\n'
        ;;
    *) die "unknown command: $1 (expected run, dry-run, status, or set-client)" ;;
esac
