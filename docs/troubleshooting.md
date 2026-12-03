# Troubleshooting

Grouped by where it breaks. Each entry is symptom → cause → fix.

## Evaluating and building

### "path … does not exist" / "not tracked by Git" / my edit has no effect

The flake is read from git. Untracked files don't exist and unstaged *new* files are invisible. `git add -A`, then retry. The pre-commit hook catches `flake.nix` references to untracked modules; it can't catch everything.

### An eval error with a wall of `lib/modules.nix` frames

`--show-trace` prints outermost frames first. The frames at the top (`system.build.toplevel`, `head`, `modules.nix:…`) are noise; the real message — often a `Failed assertions:` block — is at the **bottom**.

```fish
nh os build --show-trace 2>&1 | tail -40
```

### "attribute '…' already defined"

The same key appears twice in **one file** — a plain duplicate, not a module merge conflict. Search the file for the attribute path.

### `nix flake update nixpkgs` does nothing

`nixpkgs` follows `chaotic/nixpkgs`. Update chaotic: `nh os switch -U chaotic`.

### "Refusing to evaluate package … unfree" despite `allowUnfree = true`

Happened once when chaotic-nyx's overlay re-imported nixpkgs without the (newly deferred) config — upstream issue chaotic-cx/nyx#2276, fixed in #2304. If it recurs after an update: `nh os switch -U chaotic` first; as a temporary bridge, `NIXPKGS_ALLOW_UNFREE=1 nh os switch`. The same variable is how you get unfree packages in `nix shell nixpkgs#…`, which never sees system config.

### nvidia-open reference-check failure

`output … is not allowed to refer to … linux-…-dev` while building the NVIDIA open module.

The CachyOS kernel compresses modules, so they install as `.ko.zst`, and nixpkgs' `nuke-refs` pass only looks at `.ko` — a reference to the kernel's dev output survives inside `nvidia-modeset.ko.zst`. It only bites when the driver is built locally (a cache miss on chaotic's cache).

The fix was `lib/nvidia-zstd-refs.nix`, removed in Sep 2026 once the unpatched driver built clean; the host is back to `package = pkgs.nvidia_cachyos-bore;`. If the error returns, restore it from history (`git log --diff-filter=D -- lib/nvidia-zstd-refs.nix`) and wrap the package with it again. Its `postFixup` decompresses each `.ko.zst`, strips references, recompresses. Things to know if you bring it back:

- It's a function, not a module — keep it out of `modules/` and out of `imports`, or NixOS calls it with module arguments and fails with "unexpected argument".
- It adds `nukeReferences` explicitly; the `open` derivation doesn't inherit it from nvidia-x11.
- If the `open` drv hash doesn't change after editing the fix, the override never reached the derivation: check `nix eval ~/dots#nixosConfigurations.nixos.config.hardware.nvidia.package.open.drvPath`.
- Don't "fix" it by pinning an older driver branch — the override is version-independent.

`sign-file` SSL warnings and "missing System.map. Skipping depmod." in that build log are normal.

### `stdenv.isx86_64` / `isLinux is deprecated` warnings

Not from this repo or any input's own `.nix` files. They're emitted once when chaotic's CachyOS kernel package set is constructed. Harmless.

### A `writeShellApplication` build fails on shellcheck

It runs shellcheck with warnings as errors. Sourcing a file by variable trips SC1090 — put the `source` in its own function with `# shellcheck source=/dev/null` above it (see `scripts/themectl.sh`). It also runs with `set -euo pipefail`: using a variable before it's assigned is fatal at runtime.

### Option renamed or removed on update

Already absorbed on the current pin — useful when reading older configs or upstream examples:

| Old | Now |
|---|---|
| `services.locate.localuser` | removed (plocate has no per-user mode) — hard assertion |
| `virtualisation.libvirtd.qemu.ovmf` | removed — hard assertion; OVMF is available by default |
| `programs.git.extraConfig` | `programs.git.settings` |
| `home.pointerCursor` | needs `enable = true` |
| `poppler_utils` | `poppler-utils` |
| `services.ollama.acceleration` / `models` | `package = pkgs.ollama-vulkan` / `modelsDir` |
| `services.llama-cpp.extraFlags` | `settings` (keys are `llama-server` long flags) |

### The closure suddenly got huge

Check for packages whose defaults pull everything: `tesseract` without `enableLanguages` pulls ~1 GiB of language data (the desktop pins five languages).

## Home-manager activation

### "Existing file '….backup' would be clobbered"

A `.backup` from an earlier collision is in the way. Delete the stale `.backup` and switch again. For files an app keeps rewriting (e.g. `mimeapps.list`), `xdg.configFile."…".force = true` — which means home-manager owns the file outright, so every association you want must be declared.

### "two given paths contain a conflicting subpath"

The same package reached `home-manager-path` twice — typically listed in `home.packages` *and* installed by an HM module (`programs.foo`, nixcord, …). Remove the `home.packages` entry.

### A config change under `config/` doesn't show up

Check who owns the path: `readlink ~/.config/<app>`. If it isn't a link into the repo, a home-manager module (or an app) owns it. One owner per path.

## Desktop

### `hyprctl dispatch …` / `hyprctl keyword …` does nothing, or a Lua parse error

The config is Lua. Dispatchers are namespaced (`hl.dsp.*`) and legacy strings exit 0 while doing nothing — the pre-commit hook rejects them under `config/`. Runtime monitor changes don't go through `hyprctl keyword` either: edit `hyprland.lua` and `hyprctl reload`. To leave the session from a shell: `loginctl terminate-session $XDG_SESSION_ID`.

### Nothing tied to the session starts (bar, OSD, idle, udiskie)

`graphical-session.target` isn't active. The `hyprland.start` handler starts `hyprland-session.target`, which binds it. Check `systemctl --user status hyprland-session.target`; if the handler failed, the environment import line in `hyprland.lua` is the first suspect.

### Screen sharing offers nothing, or a share has no sound, after Hyprland restarted

OBS and Discord open a capture session and drop it before the picker shows, or a Discord share carries video but no audio. Check `busctl --user get-property org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.portal.ScreenCast AvailableCursorModes`: `u 0` means the portal frontend started while its Hyprland backend couldn't (`journalctl --user -u xdg-desktop-portal-hyprland` shows `start-limit-hit`), and it keeps those empty capabilities. The `hyprland.start` handler now clears that on every start; within a session, `systemctl --user restart xdg-desktop-portal` fixes it, and Discord needs a full quit and restart to capture sound again.

### Hyprland uses a lot of CPU

Check in this order:

1. **Persistent HDR.** A monitor profile with 10-bit + `cm = "hdr"` (in `~/.config/dots-local/hypr/monitors.lua`) keeps the colour-management pipeline running every frame on the desktop. Remove `bitdepth`, `cm` and the luminance keys from the profile when you're not watching HDR, and pin `cm = "srgb"` — left on auto it picks a wide-gamut preset and sRGB content looks washed out.
2. **Software cursors.** `hyprctl monitors | grep hardwareCursorsInUse` should say true on every output. On NVIDIA, the working combination is `no_hardware_cursors = false` + `use_cpu_buffer = true` (what's committed).
3. **Blur and animation cost** scale with resolution × refresh; at high resolution and refresh rate blur passes are expensive.
4. Known upstream issues with the same signature: hyprwm discussion #11411, issues #7156 and #9471.

### Periodic 30–45 s freezes in video, browsers, Discord

Was sched_ext: `scx_lavd` stalled media and browser threads (`sched_ext: BPF scheduler "lavd_…" disabled (runnable task stall)` in the journal) after a kernel bump outpaced scx-scheds. That's why `services.scx.enable = false` in `modules/gaming.nix`. If you re-enable it, keep `sudo systemctl stop scx` as the escape hatch — stopping the unit hands scheduling back to the kernel immediately, no reboot.

### `pkill -x foo` / `pgrep -x foo` matches nothing

Nix wrappers rename the process: `dunst` runs as `.dunst-wrapped`, `awww-daemon` as `.awww-daemon-wr` (15-char `comm` truncation). Drop `-x`, or ask the program itself (`awww query`).

### The screen never locks

Something holds an `org.freedesktop.ScreenSaver` inhibit and keeps resetting hypridle's timer — Electron apps do it for autoplaying media (animated emoji count). Watch `journalctl --user -u hypridle -f` while idle, and check the bar's idle toggle hasn't simply stopped hypridle.

If the journal shows `Resumed` a second after an `on-timeout` with no one at the desk, the timeout's own command opened or focused a window. Hyprland re-checks idle inhibitors on every window map, fullscreen change and window focus, and that re-check resets every idle timer (even when nothing is inhibiting), so the later listeners (lock, displays off) start over. Anything an idle step shows must be a layer surface (a Quickshell `PanelWindow`), which is why the screensaver is drawn by the bar. Closing an overlay that holds keyboard focus counts too, since focus goes back to a window: that is why the lock step only pauses the screensaver.

### GeForce NOW: mouse aim stops at ~180°, cursor escapes

SDL picks Wayland because the desktop profile exports `SDL_VIDEODRIVER=wayland`, and SDL2's Wayland backend can't capture the mouse. `home/flatpak.nix` overrides `SDL_VIDEODRIVER=x11` for it. Don't also set `--nosocket=wayland` — then SDL finds no Wayland socket and the client aborts (error `0x80F10000`).

### GeForce NOW (or any flatpak) breaks after a driver update

The NVIDIA GL extension is per driver version. Log out and back in (`flatpak-nvidia-gl` installs the matching one), or `systemctl --user restart flatpak-nvidia-gl`. Check with `flatpak list --runtime | string match -e nvidia` against `cat /sys/module/nvidia/version`. If Flathub hasn't published the new version yet, the install fails quietly and flatpaks stay on software GL until it does.

### A flatpak I installed disappeared

nix-flatpak uninstalls user apps that aren't declared. Add it to `packages` in `home/flatpak.nix`.

### Waydroid shows a black window or crashes on start

Waydroid's hardware rendering needs Mesa; the proprietary NVIDIA driver can't provide it, so Android has to render with SwiftShader. After `sudo waydroid init`, add to `/var/lib/waydroid/waydroid.cfg` under `[properties]`:

```
ro.hardware.gralloc=default
ro.hardware.egl=swiftshader
```

then `sudo waydroid upgrade --offline` and `sudo systemctl restart waydroid-container`. Expect it to be CPU-bound: fine for apps, not for games.

### Discord: "Cannot find module 'discord_desktop_core'"

Discord 1.0.171 and newer dropped the old module loader that the nixpkgs package relies on ([nixpkgs#587050](https://github.com/NixOS/nixpkgs/issues/587050)). `home/nixcord.nix` patches the package's `build_info.json` to set `disableUpdater` and `localModulesRoot`, which makes the new loader use the bundled modules. Discord can't write its crash logs then (`blackbox: getBlackboxDirectory error` on stderr); that does no harm. Remove the patch once nixpkgs ships its own fix.

### Discord: streams from Apple devices glitch, with colour fringing

Known, not fixed here. On this NVIDIA setup, H.264 video from Apple devices (screen shares, cameras) glitches and fringes in every Chromium-based client: the Discord app (with or without Vencord, hardware or software decoding, Wayland or XWayland) and Discord in Helium. Hardware decoding goes through nvidia-vaapi-driver, which hands out pictures before they're decoded ([nvidia-vaapi-driver#455](https://github.com/elFarto/nvidia-vaapi-driver/issues/455)); software decoding is libwebrtc's ffmpeg decoder, whose log shows `avcodec_receive_frame error: -11` on keyframes. Patching the driver to wait in `vaEndPicture` didn't help. Discord in Zen plays these streams cleanly: watch them there. Check again after a Discord or nvidia-vaapi-driver update.

## Login screen

### SDDM shows the fallback theme

In order of likelihood:

1. `metadata.desktop` must contain `QtVersion=6`. Without it SDDM 0.21 looks for the Qt 5 greeter binary, which nixpkgs doesn't ship, and falls back — right *after* logging that it loaded `theme.conf`, so that line proves nothing.
2. `services.displayManager.sddm.theme` is the theme **directory** (always `dots`, forced by the module). The palette is `dots.sddm.theme`. Setting the former to a palette name gets "theme doesn't exist".
3. Colours don't follow themectl: the greeter reads `/var/lib/dots-theme/sddm.json` over `file://`, which Qt 6 blocks unless `QML_XHR_ALLOW_FILE_READ=1` is in `GreeterEnvironment` (the module sets it when `live = true`). Setting it on the display-manager unit doesn't reach the greeter.

Cheap checks:

```fish
grep QtVersion /run/current-system/sw/share/sddm/themes/dots/metadata.desktop
cat /etc/sddm.conf.d/00-nixos.conf        # there is no /etc/sddm.conf
sudo systemctl restart display-manager    # the only full test
```

`journalctl -b` shows the current boot only — after a switch without a restart you're re-reading the old failure. Check timestamps.

## Services

### A service wrote into an empty `/mnt/…` or fails at boot

Every unit that uses an external drive should have `unitConfig.RequiresMountsFor`. Drives are `nofail` + automount, so a missing drive doesn't block boot — the dependent service just waits or fails. `dots-mounts` lists unhealthy mounts. exFAT has no permissions: if a service can't write, the fix is the mount's `uid`/`gid`/`umask` options, not `chmod`.

### A llama unit fails to start

- The GGUF isn't world-readable — the units run as `DynamicUser`.
- The model file is missing from `/var/lib/dots/models`.
- Another unit stopped when you started this one: expected, they `Conflict`.

`journalctl -u llama-coder -e`.

### qBittorrent / Prowlarr unreachable

They live in the `wg` namespace and are exposed only to Tailscale clients: use `http://<host-tailnet-ip>:8081` for qBittorrent and `http://<host-tailnet-ip>:9696` for Prowlarr. LAN access is dropped by design. Check `systemctl status wg wg-dns wg-resolv-options qbittorrent prowlarr`, that `/etc/wireguard/mullvad.conf` exists, and that `tailscale status` shows this host connected. From the host, qBittorrent is at `http://192.168.15.1:8081` and Prowlarr at `http://192.168.15.1:9696`.

### A devshell re-downloads everything after a few days

nh's GC runs with `--keep-since 4d` and reaps direnv GC roots older than that. nh ≥ 4.4 has `--keep-one` to keep one root per direnv project regardless of age — add it to `programs.nh.clean.extraArgs` in `modules/dev.nix`.

### Changes to `scripts/themectl.sh` (or any `scripts/*.sh`) don't apply

Packaged script — `git add -A && update`.

### A theme only half-applies

A template references a name that isn't a palette key and passed through unsubstituted; themectl warns `unsubstituted tokens remain in …`. A key missing from `colors.sh` no longer half-applies: `themectl set` refuses up front with `theme '<name>' is missing palette keys: …` and renders nothing. See [Theming](theming.md#palette-format).

## Known rough edges

Things in the repo today that are wrong or brittle, not yet fixed:

| Where | Issue |
|---|---|
| `config/yazi/keymap.toml` | `g d` jumps to `~/dots`, not `dots.repoPath` (a static TOML file can't read the option) |
