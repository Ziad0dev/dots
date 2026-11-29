#!/usr/bin/env bash
set -euo pipefail
# List desktop applications for the launcher as JSON lines.
# from github.com/bgibson72/yahr-quickshell with modifications

# Blacklist - apps to hide (add desktop file basenames here)
BLACKLIST=(
    "xfce4-about.desktop"
    "avahi-discover.desktop"
    "bssh.desktop"
    "bvnc.desktop"
    "qv4l2.desktop"
    "qvidcap.desktop"
    "lstopo.desktop"
    "uuctl.desktop"
    "codium.desktop"          # Hide regular VSCodium (keep Wayland version)
    "xgps.desktop"            # Hide Xgps
    "xgpsspeed.desktop"       # Hide Xgpsspeed
)

# Whitelist - always include these desktop files
WHITELIST=(
    "wallpaper.desktop"
    "theme.desktop"
    "powermenu.desktop"
)

# Data dirs, local first so overrides work. rise: from XDG_DATA_DIRS (NixOS
# keeps applications and icons in the profiles, not /usr/share).
DATA_DIRS=("$HOME/.local/share")
IFS=: read -r -a _xdg <<<"${XDG_DATA_DIRS:-/etc/profiles/per-user/${USER:-}/share:/run/current-system/sw/share:/usr/local/share:/usr/share}"
DATA_DIRS+=("${_xdg[@]}" "/etc/profiles/per-user/${USER:-}/share" "/run/current-system/sw/share" "/usr/share")

# Search paths for .desktop files
SEARCH_PATHS=()
for d in "${DATA_DIRS[@]}"; do
    [[ -n "$d" ]] && SEARCH_PATHS+=("$d/applications")
done
SEARCH_PATHS+=("$HOME/.local/share/flatpak/exports/share/applications" "/var/lib/flatpak/exports/share/applications")

# Escape a string for JSON.
json_str() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\r'/}"
    s="${s//$'\n'/ }"
    printf '"%s"' "$s"
}

# Function to find icon path
find_icon() {
    local icon_name="$1"
    local theme="Papirus"
    icon_name="${icon_name#theme://}"
    [[ -z "$icon_name" ]] && { printf ''; return; }
    [[ "$icon_name" == /* ]] && { printf '%s' "$icon_name"; return; }

    local exts=(png svg xpm)
    local sizes=(64 48 128 256 32 24 22 16 512 scalable) # rise: crisp ones first
    local icon_bases=()
    local d base size ext subdir candidate scalable
    for d in "${DATA_DIRS[@]}"; do icon_bases+=("$d/icons/$theme"); done
    for d in "${DATA_DIRS[@]}"; do icon_bases+=("$d/icons/hicolor"); done

    for base in "${icon_bases[@]}"; do
        for size in "${sizes[@]}"; do
            for ext in "${exts[@]}"; do
                for subdir in apps actions status devices places panel mimetypes; do
                    candidate="$base/${size}x${size}/$subdir/$icon_name.$ext"
                    [[ -f "$candidate" ]] && { printf '%s' "$candidate"; return; }
                done
                scalable="$base/scalable/apps/$icon_name.$ext"
                [[ -f "$scalable" ]] && { printf '%s' "$scalable"; return; }
            done
        done
    done

    for d in "${DATA_DIRS[@]}"; do
        for ext in "${exts[@]}"; do
            [[ -f "$d/pixmaps/$icon_name.$ext" ]] && { printf '%s' "$d/pixmaps/$icon_name.$ext"; return; }
        done
    done

    printf '%s' "$icon_name"
}

# Collect all desktop files and process
declare -A seen_apps

for dir in "${SEARCH_PATHS[@]}"; do
    [[ ! -d "$dir" ]] && continue

    while IFS= read -r -d '' desktop_file; do
        basename_file=$(basename -- "$desktop_file")

        # Skip duplicates (local overrides system)
        [[ -n "${seen_apps[$basename_file]:-}" ]] && continue
        seen_apps[$basename_file]=1

        # Skip blacklisted unless whitelisted
        skip=0
        for blacklisted in "${BLACKLIST[@]}"; do
            [[ "$basename_file" == "$blacklisted" ]] && skip=1 && break
        done
        for whitelisted in "${WHITELIST[@]}"; do
            [[ "$basename_file" == "$whitelisted" ]] && skip=0 && break
        done
        [[ $skip -eq 1 ]] && continue

        # Parse only the [Desktop Entry] section so action blocks can't
        # shadow Name/Exec/NoDisplay.
        in_entry=0
        no_display=""
        hidden=""
        entry_type=""
        name=""
        comment=""
        icon=""
        exec_cmd=""
        wm_class=""

        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%$'\r'}"
            case "$line" in
                "[Desktop Entry]")
                    in_entry=1
                    continue
                    ;;
                "["*"]")
                    [[ $in_entry -eq 1 ]] && break
                    continue
                    ;;
            esac
            [[ $in_entry -eq 0 ]] && continue
            case "$line" in
                NoDisplay=*)       no_display="${line#NoDisplay=}" ;;
                Hidden=*)          hidden="${line#Hidden=}" ;;
                Type=*)            entry_type="${line#Type=}" ;;
                Name=*)            [[ -z "$name" ]] && name="${line#Name=}" ;;
                Comment=*)         [[ -z "$comment" ]] && comment="${line#Comment=}" ;;
                Icon=*)            [[ -z "$icon" ]] && icon="${line#Icon=}" ;;
                Exec=*)            [[ -z "$exec_cmd" ]] && exec_cmd="${line#Exec=}" ;;
                StartupWMClass=*)  [[ -z "$wm_class" ]] && wm_class="${line#StartupWMClass=}" ;;
            esac
        done < "$desktop_file"

        [[ "$no_display" == "true" || "$hidden" == "true" ]] && continue
        [[ -n "$entry_type" && "$entry_type" != "Application" ]] && continue
        [[ -z "$name" || -z "$exec_cmd" ]] && continue
        [[ -z "$comment" ]] && comment="Application"

        icon_path=$(find_icon "$icon")

        printf '{"name":%s,"comment":%s,"icon":%s,"exec":%s,"wmClass":%s,"desktopId":%s}\n' \
            "$(json_str "$name")" \
            "$(json_str "$comment")" \
            "$(json_str "$icon_path")" \
            "$(json_str "$exec_cmd")" \
            "$(json_str "$wm_class")" \
            "$(json_str "$basename_file")"

    done < <(find -L "$dir" -name "*.desktop" -type f -print0 2>/dev/null)
done | sort -u
