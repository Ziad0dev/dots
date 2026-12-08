#!/usr/bin/env bash
# privacy-check.sh — thin wrapper invoking scripts/hook-helper.py privacy.
set -o errexit -o nounset -o pipefail
exec python3 -I "$(dirname -- "$0")/hook-helper.py" privacy "$@"
