#!/bin/sh
set -eu
dir="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}"
mkdir -p "$dir"
out="$dir/dots-i3status.toml"
theme="${XDG_STATE_HOME:-$HOME/.local/state}/dots/theme/i3status-rs.toml"
tmp=$(mktemp "${out}.XXXXXX")
trap 'rm -f "$tmp"' EXIT INT TERM
cat "$HOME/.config/sway/status.toml" >"$tmp"
if [ -f "$theme" ]; then
    cat "$theme" >>"$tmp"
fi
mv -f "$tmp" "$out"
trap - EXIT INT TERM
[ "${1:-}" = build ] && exit 0
exec i3status-rs "$out"
