#!/usr/bin/env bash
# Snapshot the notes. Run it from cron, a timer, or by hand.
#   ./tools/backup.sh [destination-directory]
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")/.." && pwd)"
db="${DB_PATH:-$here/data.db}"
dest="${1:-${BACKUP_DIR:-$here/backups}}"
mkdir -p -- "$dest"
stamp="$(date +%Y%m%d-%H%M%S)"
python3 -I - "$db" "$dest/data-$stamp.db" <<'PY'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True, timeout=15)
dst = sqlite3.connect(sys.argv[2], timeout=15)
try:
    src.backup(dst)
finally:
    dst.close()
    src.close()
PY
sqlite3 -- "$dest/data-$stamp.db" ".dump" > "$dest/notes-$stamp.sql.tmp"
mv -f -- "$dest/notes-$stamp.sql.tmp" "$dest/notes-$stamp.sql"
prune() {
  local pattern=$1
  local -a files=()
  mapfile -d '' -t files < <(
    find "$dest" -maxdepth 1 -type f -name "$pattern" -printf '%T@\t%p\0' \
      | sort -z -rn \
      | cut -z -f2-
  )
  if (( ${#files[@]} > 14 )); then
    rm -f -- "${files[@]:14}"
  fi
}
prune 'data-*.db'
prune 'notes-*.sql'
echo "$dest/notes-$stamp.sql"
