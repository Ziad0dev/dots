# dots-ghost: Koenigsegg "Ghost Mode" & multi-slide autoshow for Quickshell (rise)
#
# Usage:
#   dots-ghost on               Open all showcase panels/widgets at once
#   dots-ghost off              Close everything opened by `dots-ghost on`
#   dots-ghost layout [ws]      Arrange floating windows into an asymmetric bento grid
#   dots-ghost shoot [dir]      Capture a 7-slide r/unixporn gallery of the focused monitor

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/dots"
state_file="$state_dir/ghost-mode.state"

qs_call() {
    qs -c rise ipc call "$@" >/dev/null 2>&1 || true
}

focused_monitor() {
    hyprctl monitors -j | jq -r '.[] | select(.focused == true) | .name' | head -n 1
}

arrange_bento() {
    local ws="${1:-}"
    if [[ -z "$ws" ]]; then
        ws=$(hyprctl activeworkspace -j | jq -r '.id')
    fi

    local mon_json
    mon_json=$(hyprctl monitors -j | jq -c --argjson ws "$ws" '
        (map(select(.activeWorkspace.id == $ws)) + map(select(.focused == true)) + .)[0]
    ')
    local mw mh rl rt rr rb
    mw=$(jq -r '(.width / .scale) | floor' <<<"$mon_json")
    mh=$(jq -r '(.height / .scale) | floor' <<<"$mon_json")
    rl=$(jq -r '.reserved[0] // 0' <<<"$mon_json")
    rt=$(jq -r '.reserved[1] // 0' <<<"$mon_json")
    rr=$(jq -r '.reserved[2] // 0' <<<"$mon_json")
    rb=$(jq -r '.reserved[3] // 0' <<<"$mon_json")

    local ux=$((rl))
    local uy=$((rt))
    local uw=$((mw - rl - rr))
    local uh=$((mh - rt - rb))

    # Proportional outer margins (~3% X, ~4.5% Y) and crisp ~1.5% gutter
    local mx=$((uw * 28 / 1000))
    local my=$((uh * 42 / 1000))
    local gap=$((uw * 14 / 1000))

    local inner_w=$((uw - 2 * mx))
    local inner_h=$((uh - 2 * my))
    local left_w=$(((inner_w - gap) * 52 / 100))
    local right_w=$((inner_w - gap - left_w))
    local lx=$((ux + mx))
    local rx=$((lx + left_w + gap))

    # Intentionally offset left/right horizontal splits for an asymmetric bento look
    local lt_h=$(((inner_h - gap) * 60 / 100))
    local lb_h=$((inner_h - gap - lt_h))
    local rt_h=$(((inner_h - gap) * 64 / 100))
    local rb_h=$((inner_h - gap - rt_h))

    local lt_y=$((uy + my))
    local lb_y=$((lt_y + lt_h + gap))
    local rt_y=$((uy + my))
    local rb_y=$((rt_y + rt_h + gap))

    local -a addrs=()
    mapfile -t addrs < <(
        hyprctl clients -j | jq -r --argjson ws "$ws" '
            [.[] | select(.workspace.id == $ws and .floating == true)]
            | sort_by(
                if (.class | test("zen|firefox|helium|chromium"; "i")) then 0
                elif (.title | test("nvim|vim|code"; "i")) then 1
                elif (.title | test("yazi|ranger|broot"; "i")) then 2
                else 3 end
              )
            | .[].address
        '
    )

    if ((${#addrs[@]} == 0)); then
        printf 'dots-ghost: no floating windows on workspace %s\n' "$ws" >&2
        return 1
    fi

    # Slot order: 0=top-left (browser), 1=top-right (editor),
    #             2=bottom-left (file manager), 3=bottom-right (fetch)
    local -a xs=("$lx" "$rx" "$lx" "$rx")
    local -a ys=("$lt_y" "$rt_y" "$lb_y" "$rb_y")
    local -a ws_arr=("$left_w" "$right_w" "$left_w" "$right_w")
    local -a hs_arr=("$lt_h" "$rt_h" "$lb_h" "$rb_h")

    local batch=""
    local i
    for i in "${!addrs[@]}"; do
        ((i < 4)) || break
        local a="${addrs[$i]}"
        batch+="dispatch hl.dsp.window.resize({ x = ${ws_arr[$i]}, y = ${hs_arr[$i]}, relative = false, window = 'address:${a}' }); "
        batch+="dispatch hl.dsp.window.move({ x = ${xs[$i]}, y = ${ys[$i]}, relative = false, window = 'address:${a}' }); "
    done

    hyprctl --batch "$batch" >/dev/null
    printf 'dots-ghost: arranged %d floating windows on workspace %s\n' "${#addrs[@]}" "$ws"
}

ghost_on() {
    mkdir -p "$state_dir"
    if [[ -f "$state_file" ]]; then
        printf 'dots-ghost: already active (run "dots-ghost off" first)\n' >&2
        return 0
    fi

    : >"$state_file"
    # Open non-conflicting Quickshell panels, drawers, widgets, and pet
    qs_call widgets enable clock
    qs_call widgets enable music
    qs_call widgets enable lyrics
    qs_call cavaWidget toggle
    qs_call dashboard toggle
    qs_call ai toggle
    qs_call utilities toggle
    qs_call gamebar toggle
    qs_call popout open media
    qs_call pet appear
    printf 'active\n' >"$state_file"
    printf 'dots-ghost: ghost mode ON\n'
}

ghost_off() {
    qs_call popout close
    qs_call pet hide
    qs_call nexus close
    qs_call expose hide
    qs_call screensaver stop

    if [[ -f "$state_file" ]]; then
        qs_call gamebar toggle
        qs_call utilities toggle
        qs_call ai toggle
        qs_call dashboard toggle
        qs_call cavaWidget toggle
        qs_call widgets disable clock
        qs_call widgets disable music
        qs_call widgets disable lyrics
        rm -f "$state_file"
    fi
    printf 'dots-ghost: ghost mode OFF\n'
}

snap() {
    local mon="$1"
    local path="$2"
    local delay="${3:-0.9}"
    sleep "$delay"
    grim -o "$mon" -- "$path"
    printf '  captured %s\n' "$path"
}

shoot_gallery() {
    local out_dir="${1:-$HOME/Pictures/showcase-$(date +%Y-%m-%d_%H-%M)}"
    mkdir -p -- "$out_dir"

    local mon
    mon=$(focused_monitor)
    if [[ -z "$mon" ]]; then
        printf 'dots-ghost: could not detect focused monitor\n' >&2
        return 1
    fi

    # Always leave the desktop clean if interrupted mid-shoot
    trap 'ghost_off >/dev/null 2>&1 || true' EXIT

    printf 'dots-ghost: capturing 7-slide autoshow on %s -> %s\n' "$mon" "$out_dir"

    # Slide 1: Clean Bento Hero + Desktop Widgets + Cava
    qs_call widgets enable clock
    qs_call widgets enable music
    qs_call widgets enable lyrics
    qs_call cavaWidget toggle
    snap "$mon" "$out_dir/01-hero.png" 1.0

    # Slide 2: Full Koenigsegg Ghost Mode (everything open at once)
    qs_call dashboard toggle
    qs_call ai toggle
    qs_call utilities toggle
    qs_call gamebar toggle
    qs_call popout open media
    qs_call pet appear
    snap "$mon" "$out_dir/02-ghost-mode.png" 1.2

    # Close Ghost Mode extras before individual feature slides
    qs_call pet hide
    qs_call popout close
    qs_call utilities toggle
    qs_call ai toggle
    qs_call cavaWidget toggle

    # Slide 3: Command Center (Dashboard + Calendar popout + GameBar)
    qs_call popout open calendar
    snap "$mon" "$out_dir/03-command-center.png" 1.0
    qs_call popout close
    qs_call gamebar toggle
    qs_call dashboard toggle

    # Slide 4: 3D Theme Picker
    qs_call picker theme
    snap "$mon" "$out_dir/04-theme-picker.png" 1.1
    qs_call picker theme

    # Slide 5: AI Drawer + Oracle + Nexus
    qs_call ai toggle
    qs_call oracle toggle
    qs_call nexus open home
    snap "$mon" "$out_dir/05-ai-oracle-nexus.png" 1.1
    qs_call nexus close
    qs_call oracle toggle
    qs_call ai toggle

    # Slide 6: Expose / Overview
    qs_call expose open
    snap "$mon" "$out_dir/06-expose.png" 1.0
    qs_call expose hide

    # Slide 7: Animated NixOS Screensaver
    qs_call screensaver start
    snap "$mon" "$out_dir/07-screensaver.png" 1.5
    qs_call screensaver stop

    # Clean up desktop widgets
    qs_call widgets disable clock
    qs_call widgets disable music
    qs_call widgets disable lyrics
    trap - EXIT

    printf 'dots-ghost: done — 7 slides saved in %s\n' "$out_dir"
}

cmd="${1:-}"
shift || true

case "$cmd" in
    on) ghost_on ;;
    off) ghost_off ;;
    layout) arrange_bento "${1:-}" ;;
    shoot) shoot_gallery "${1:-}" ;;
    *)
        printf 'usage: dots-ghost {on | off | layout [workspace] | shoot [out_dir]}\n' >&2
        exit 2
        ;;
esac
