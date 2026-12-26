# Scripts & commands

Most commands here are implemented in the strictly typed Python package `pkgs/dots-cli/` and exposed via thin `writeShellApplication` wrappers (strict mode, shellcheck at build time). **Editing a module under `pkgs/dots-cli/` does nothing until you rebuild** — the copy on PATH is in the store. The exceptions, which run straight from the repo, are marked.

## themectl

Full reference in [Theming](theming.md).

```
themectl set <name> | current | list | next | prev | reload
themectl bg [set <path> | next | prev]
```

`DOTS_DIR` overrides where it looks for the repo (default `~/dots`).

## `dots-*` shims

Every `dots-*` name below is a symlink to `dots-compat`, which invokes `pkgs/dots-cli/dots_cli/compat.py` with `"$0"` to dispatch on the invoked name. They exist so the Quickshell bar has a stable command vocabulary. An unknown name exits 127.

### State and toggles

| Command | Does |
|---|---|
| `dots-theme-set <name>` | `themectl set <name>` |
| `dots-theme-bg-set <path>` | `themectl bg set <path>` |
| `dots-toggle-idle` | Stop/start the `hypridle` user unit; prints `on`/`off` |
| `dots-toggle-notification-silencing` | Toggle do-not-disturb in `~/.local/state/dots/notifications.json` (the Quickshell notification service watches it) |
| `dots-audio-input-mute` | Toggle mute on the default PipeWire source |
| `dots-llm [status\|next\|off]` | Which LLM unit is running / cycle to the next / stop all (order: `llama-cpp llama-qwen4 llama-uncensored llama-hermes llama-sec llama-agent llama-gemma llama-coder llama-inkling llama-bonsai llama-minicpm llama-fim ollama`) |
| `dots-shell lock` | `quickshell -c lock` |
| `dots-shell restart` | Restart the bar |
| `dots-shell notifications status` / `idle status` | JSON / on-off for the bar |

### Status (print, never fail)

| Command | Prints |
|---|---|
| `dots-updates` | `1` if the locked chaotic rev differs from chaotic-nyx `HEAD`, else `0` (cached 1 h in `~/.cache/dots-updates`) |
| `dots-update-available` | `1` if `flake.lock` is older than 7 days, else nothing |
| `dots-mounts` | Space-separated names of unhealthy mounts among `/mnt/media /mnt/backup /mnt/pool1`; empty means all fine |
| `dots-qbt` | `<downloading> <dl B/s> <up B/s>` from the qBittorrent API, or `off` |
| `dots-weather`, `dots-weather-status` | One-line wttr.in summary |
| `dots-brightness-display` | Backlight percent (100 on a desktop with no backlight) |
| `dots-hw-display` | Backlight device name, if any |
| `dots-voxtype-model` | Current whisper model |
| `dots-screenrecord-filename` | Next `~/Videos/recording-<timestamp>.mp4` path |

### Launchers

These open a floating terminal (`$DOTS_TERMINAL`, default ghostty) with window class `com.dots.float`, as a transient systemd scope so it outlives the bar.

| Command | Opens |
|---|---|
| `dots-update` | `nh os switch` in `~/dots`, waits for Enter |
| `dots-launch-wifi` | impala |
| `dots-launch-bluetooth` | bluetui |
| `dots-launch-audio` | wiremix |
| `dots-launch-or-focus-tui <cmd>` | `<cmd>` (always launches; doesn't focus an existing one) |
| `dots-launch-floating-terminal-with-presentation <cmd>` | `<cmd>` |
| `dots-tz-select` | Points at `time.timeZone` in `hosts/nixos/configuration.nix` (timedatectl can't change a declarative zone) |
| `dots-voxtype-config` | fzf over whisper models → `voxtype set-model` |

### Capture and OSD

| Command | Does |
|---|---|
| `dots-capture-screenrecording` | Start recording the focused output (HEVC, desktop audio) to `~/Videos` as transient unit `dots-gsr`; `DOTS_GSR_ARGS` replaces the capture flags |
| `dots-capture-screenrecording --region` | Pick an area with `slurp`, then record just that (same encoder settings; Esc cancels; refuses to start a second recording) |
| `dots-capture-screenrecording --stop` | Stop `dots-gsr` (SIGINT, so the mp4 is finalised) |
| `dots-capture-screenrecording --save-replay` | Dump the replay buffer if `gsr-replay` is armed |
| `dots-swayosd-client`, `dots-swayosd-brightness` | Pass through to `swayosd-client` (no-op if missing) |

### Adding a shim

1. Add a handler entry to `pkgs/dots-cli/dots_cli/compat.py`.
2. Add the name to `shimNames` in `home/quickshell-rise/paths.nix` — without this the symlink isn't created.
3. `git add -A && update`.

## Other packaged commands

| Command | From | Usage |
|---|---|---|
| `voxtype` | `pkgs/dots-cli/dots_cli/voxtype.py` | `toggle` · `start` · `stop` · `status [json]` · `model` · `models` · `set-model <path>`. Models: `ggml-*.bin` in `$VOXTYPE_MODEL_DIR` (default `~/.local/share/voxtype/models`) |
| `dots-nightlight` | `home/quickshell-rise/services.nix` | `on` · `off` · `toggle` · `status` |
| `dots-vpn` | `home/quickshell-rise/services.nix` | `on` · `off` · `toggle` · `status` — Mullvad on the host |
| `dots-bar-tools` | `pkgs/dots-cli/dots_cli/bar_tools.py` | `tz <Zone>…` · `remind add <sec> <text>` / `list` / `cancel <unit>` · `disk targets` / `run <dir>` · `remote` — backends of the bar's Omarchy-style tools |
| `dots-layout current\|next\|back\|set <mode> [ws]\|default [mode]` | `pkgs/dots-cli/dots_cli/layout.py` | per-workspace tiling, scrolling or floating (`SUPER + T`); see [Workspace layouts](desktop.md#workspace-layouts) |
| `dots-ghost on\|off\|layout [ws]\|shoot [dir]` | `pkgs/dots-cli/dots_cli/ghost.py` | showcase mode: open all Quickshell panels/widgets at once (`on`/`off`), arrange floating windows into an asymmetric bento grid (`layout`), or capture a 7-slide gallery (`shoot`) |
| `dots-set-wallpaper <file>` | `pkgs/dots-cli/dots_cli/set_wallpaper.py` | hands the file to Rise (its own transition), else awww; records the choice |
| `dots-current-wallpaper` | `scripts/dots-current-wallpaper.sh` | Print the current wallpaper path |
| `dots-thumb-prune` | `home/quickshell-rise/services.nix` | Prune picker thumbnails (weekly timer) |
| `nvim-synctex <line> <file>` | `home/documents.nix` | Zathura → Neovim inverse search |
| `fhs` | `modules/foreign.nix` | FHS bash — see [Development](development.md#foreign-binaries) |
| `dots-look` | `pkgs/dots-cli/dots_cli/look.py` | `anim [pick\|list\|<name>]` · `shader [pick\|list\|off\|<name>]` · `blur [on\|off\|toggle\|status]` · `glass [on\|off\|toggle\|status]` · `dev [on\|off\|toggle\|status]` · `game [on\|off\|toggle\|status]` |
| `dots-songrec` | `pkgs/dots-cli/dots_cli/songrec.py` | `desktop` (default) · `mic` · `history [n]` |
| `dots-lens` | `scripts/dots-lens.sh` | region → clipboard → lens.google.com |
| `dots-shot` | `pkgs/dots-cli/dots_cli/shot.py` | `region`/`screen`/`window` screenshot → `~/Pictures` + clipboard + notification (Open / Edit in satty) |
| `dots-phone` | `pkgs/dots-cli/dots_cli/phone.py` (`home/phone.nix`) | `ring` · `send [file…]` · `send-clipboard` · `sms` · `pair` (KDE Connect) · `mirror` · `webcam [back\|front\|stop]` (scrcpy) · `qr [text]` · `wifi-qr` · `quickshare` — see [Phone](desktop.md#phone) |
| `dots-say` | `scripts/dots-say.py` | `[toggle\|stop] [text…]` — Kokoro TTS; only with `dots.tts.enable = true` |
| `dots-mono` | `pkgs/dots-cli/dots_cli/audio.py` | `on` · `off` · `toggle` · `status` |
| `dots-usb-sound` | `pkgs/dots-cli/dots_cli/audio.py` | `watch` (the unit) · `on` · `off` · `toggle` · `status` |
| `dots-diskio` | `scripts/dots-diskio.py` | live disk I/O and dirty/writeback totals |
| `dots-screentime` | `scripts/dots-screentime.py` | `daemon` (the unit) · `today` · `yesterday` · `week` · `month` · `YYYY-MM-DD` |
| `dots-gif` | `pkgs/dots-cli/dots_cli/media.py` | `<video> [-s start] [-t seconds] [-f fps] [-w width] [-o out.gif]` |
| `dots-wallpapers` | `pkgs/dots-cli/dots_cli/wallpapers.py` | `sync [dark\|light\|all]` · `status` · `remove` |
| `dots-timemachine` | `pkgs/dots-cli/dots_cli/timemachine.py` | no args: pick a commit · `back` · `status` · `<commit>` |
| `dots-cloud-backup` | `pkgs/dots-cli/dots_cli/cloud_backup.py` (`home/cloud-backup.nix`) | `run` · `dry-run` · `status` · `set-client [client_secret.json]` — non-destructive `rclone copy` of non-sensitive media |

## Run from the repo

| Script | Usage |
|---|---|
| `scripts/git-hooks/pre-commit` | Run by git; see [Workflow](workflow.md#commit-checks) |
| `scripts/rise-upstream.sh` | Track the upstream Rise repo the bar was vendored from: `status`, `diff [file]`, `ahead [rev]`, `pin <rev>` (the pin lives in `config/quickshell/rise/.upstream-rev`) |
| `scripts/ai-lint.py` | Strict complexity, static typing, and discriminated-union ratchet (`--ratchet`, `--strict`, `--shrink-baseline`) |
| `scripts/flake-audit.py` | Scoped `flake.lock` supply-chain diff reviewer (`scripts/flake_audit/`): compares third-party inputs between `HEAD` and `WORKTREE` (or `--base`/`--head`), runs deterministic heuristics, and reviews each diff via `agy` (default `gemini-4-neon-medium`) or a local LLM on `:8080`/`:11434` (`--backend agy\|local\|auto`, `--model`, `--no-llm`, `--include-all`, `--input <name>`) |
| `scripts/dots-install.py` | Auto-install NixOS on a new machine with `lib/disko.nix` (`nix run github:Ziad0dev/dots#install`, `pkgs/dots-install/default.nix`, `scripts/dots_install/`); see [Getting started](install.md#automated-install-on-a-new-machine-dots-install) |
| `config/zen/zen-theme-link.sh` | Link `config/zen/*.css`, plus the rendered `dots-palette.css` and `dots-sites.css`, into every Zen profile's `chrome/`. `SRC` (default: the directory the script is in) / `ROOT` env override source and profile root. Launch Zen once first so a profile exists |
| `config/quickshell/rise/scripts/*` | Bar helpers: `antigravity-usage`, `github-inbox`, `qs-dns`, `qs-kb-fetch`, `qs-thumb` |

## Fish

| Abbrev | Expands to |
|---|---|
| `update` | `nh os switch` (desktop) · `nh home switch` (standalone minimal) |
| `upall` | the above + `-u` |
| `flakeup` | `nix flake update --flake <repoPath>` |
| `g` `gst` `gco` `gp` `gl` | git, status, checkout, push, pull |
| `tw` `tc` `tf` | `typst watch`, `typst compile`, `typstyle -i` |
| `lmk` `lmc` | `latexmk -pdf -pvc -interaction=nonstopmode`, `latexmk -C` |
| `o` `oo` `brewup` | macOS only: `open`, `open .`, brew update + upgrade |

| Alias / function | |
|---|---|
| `ll`, `la`, `edit` | `ls -l`, `ls -la`, `sudo -e` |
| `dnx <files…>` | Transcode to DNxHR HQ `.mov` for DaVinci Resolve |
| `y` | yazi, `cd`s to where you quit |
| `gpu-check` | running `llama-*` units + `ollama ps` |
| `gpu-free` | stop every `llama-*` unit and unload Ollama's models |
| `omp-local` | OMP with local Qwen3.5 9B via Ollama; normal `omp` keeps its configured model |
| `omp-inkling` | OMP with local Inkling 2 Mini (`inkling-2-mini`, 16k VRAM-safe wrapper over `hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL`) via Ollama |
| `ladybird-gpu` | Launch `Ladybird --disable-sandbox` so Vulkan/ANGLE/Fontconfig work on NixOS while keeping `pkgs.ladybird` on the binary cache |

Fish starts in vi mode and sources the themed fzf colours.

## Units worth knowing

| Unit | Scope | |
|---|---|---|
| `quickshell` | user | the bar; bound to `hyprland-session.target` |
| `hypridle` | user | idle → lock → DPMS |
| `swayosd`, `cliphist`, `dunst` + `dotsDunstTheme` (sway only) | user | session plumbing |
| `dots-gammastep` | user | night light (on demand) |
| `dots-usb-sound`, `dots-screentime` | user | USB plug sounds, app focus log |
| `gsr-replay` | user | replay buffer (on demand) |
| `dots-gsr` | user, transient | manual screen recording |
| `flatpak-managed-install` | user | nix-flatpak: declared apps, after each switch |
| `flatpak-nvidia-gl` | user | GL extension for the loaded NVIDIA driver, at login |
| `mpd`, `mpdris2` | user | music |
| `dots-ai-usage.timer`, `dots-thumb-prune.timer`, `flatpak-prune.timer` | user | housekeeping |
| `llama-cpp`, `llama-qwen4`, `llama-uncensored`, `llama-hermes`, `llama-sec`, `llama-agent`, `llama-gemma`, `llama-coder`, `llama-inkling`, `llama-bonsai`, `llama-minicpm`, `llama-fim`, `ollama` | system | LLMs, startable without sudo |
| `wg`, `wg-dns`, `qbittorrent`, `prowlarr`, `flaresolverr` | system | VPN namespace |
| `jellyfin`, `radarr`, `sonarr`, `audiobookshelf`, `calibre-web` | system | media |
| `restic-backups-home` | system | backup (daily timer) |
| `hello-page`, `hello-page-serve` | system | tailnet site |
| `power-profiles-daemon`, `cpu-power-limit` | system | EPP switching (bar power-profile button), RAPL limits |
