#!/usr/bin/env bash
# audit.sh — thin wrapper invoking scripts/audit-helper.py with nix tool fallback.
set -o errexit -o nounset -o pipefail

SCRIPT="$(realpath -- "$0")"
REPO="$(cd -- "$(dirname -- "$SCRIPT")/.." && pwd)"
cd "$REPO"

if ! command -v python3 >/dev/null 2>&1; then
    exec nix shell --inputs-from . nixpkgs#python3 --command bash "$SCRIPT" "$@"
fi

missing_raw="$(python3 -I "$REPO/scripts/audit-helper.py" --missing-tools "$@")"
if [[ -n $missing_raw ]]; then
    if [[ -n ${DOTS_AUDIT_WRAPPED:-} ]] || ! command -v nix >/dev/null 2>&1; then
        printf 'audit: missing tools (and no nix to fetch them): %s\n' "$missing_raw" >&2
        exit 127
    fi
    read -r -a tools <<<"$missing_raw"
    pkgs=("${tools[@]/#/nixpkgs#}")
    exec nix shell --inputs-from . "${pkgs[@]}" \
        --command env DOTS_AUDIT_WRAPPED=1 python3 -I "$REPO/scripts/audit-helper.py" "$@"
fi

exec python3 -I "$REPO/scripts/audit-helper.py" "$@"
