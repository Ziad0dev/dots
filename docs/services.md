# Services

## Ports

On the LAN only Jellyfin, Seerr, Plex, LocalSend, the canary decoys and mDNS are admitted; on the tailnet only Jellyfin, the page and the VPN namespace's port mappings. Other services use loopback or the VPN namespace; Radarr and Sonarr bind wildcard sockets but the host firewall admits them only from the VPN namespace bridge.

| Service | Address | Reachable from |
|---|---|---|
| Jellyfin | `:8096` http, `:8920` https; `tailscale serve` on 8443 | LAN (`enp5s0`) and tailnet (`tailscale0`) |
| Seerr (Jellyseerr) | `:5055` | LAN (`enp5s0`) and tailnet (`tailscale0`) |
| soulseek-rs | `:2234` | not opened (the WAN is behind CGNAT, so no port forward can reach it) |
| qBittorrent web UI | `:8081` in namespace `wg` | tailnet via port mapping; host at `http://192.168.15.1:8081` (only Sonarr, Radarr and your user) |
| Prowlarr | `:9696` in namespace `wg` | tailnet via port mapping; host at the namespace address |
| FlareSolverr | `127.0.0.1:8191` in namespace `wg` | Prowlarr only |
| Radarr / Sonarr | `*:7878` / `*:8989` | host; firewall admits the VPN namespace bridge only |
| Bazarr | `127.0.0.1:6767` | host |
| Audiobookshelf | `127.0.0.1:8000` | host |
| calibre-web | `127.0.0.1:8083` | host |
| llama.cpp units | `127.0.0.1:8080` | host |
| llama-fim | `127.0.0.1:8012` | host |
| Ollama | `127.0.0.1:11434` | host |
| MPD | `127.0.0.1:6600` (socket-activated) | host |
| hello-page | `127.0.0.1:8137` → `tailscale serve` on 443 | tailnet (HTTPS) |
| Avahi | `:5353/udp` | LAN |
| Canary honeypot (`dots-canary`) | `:2222`, `:8888`, `:3389` | LAN (`enp5s0`) only |

## Media

`/mnt/media` is an exFAT drive (`modules/media.nix`) mounted with the user as owner and gid 3000 (`media`), `dmask=0002` / `fmask=0113` so the whole media group can write. It's `nofail` + `x-systemd.automount`; every unit that touches it has `RequiresMountsFor = /mnt/media`, so services wait for the drive instead of writing into an empty mountpoint.

| Service | Notes |
|---|---|
| **Jellyfin** | NVENC. Decode: h264, hevc, hevc10, vp8, vp9, av1, mpeg2, vc1. Encode: HEVC on, AV1 off. Tone mapping on, transcode throttling on, CRF 21 (h264) / 26 (h265). `DeviceAllow` adds `nvidia0`, `nvidia-uvm(-tools)`, `nvidia-modeset`. `forceEncodingConfig = true` — encoding settings changed in the web UI are overwritten on restart; change them in Nix |
| **Radarr / Sonarr** | group `media`, `lib/hardening.nix` with `ReadWritePaths = /mnt/media` |
| **Seerr** | `services.seerr` on `:5055` (formerly Jellyseerr/Overseerr, `modules/media.nix`). Mobile-friendly PWA request UI for Jellyfin/Plex + Radarr + Sonarr; admitted on LAN and `tailscale0` only |
| **Bazarr** | `modules/subtitles.nix`. Downloads missing English subtitles for everything Sonarr and Radarr manage and saves them as `.en.srt` next to the video; an embedded English track counts as present. Group `media`, the nixpkgs sandbox. Its settings come from Nix (`services.bazarr.settings`, applied at every start, so web-UI edits to those keys don't stick). Sources that need no account: gestdown, yifysubtitles, bsplayer, subtitlecat, subf2m (sent a browser User-Agent, which it requires). Sources with a free account or key each switch on by themselves once their keys are in `secrets/nixos.yaml`, and each has its own daily limit: OpenSubtitles.com (`opensubtitles-username` and `opensubtitles-password`, 20 downloads a day, hash matching), subdl (`subdl-api-key`, from subdl.com) and SubSource (`subsource-api-key`, from subsource.net). Bazarr reads them through `LoadCredential`, and changing one restarts it. An episode needs a 66% match (series, season and episode; Bazarr's default 90% also needs the year, which bare `Show.S01E01.mkv` files rarely get), and anything below 90% is re-timed to the audio with ffsubsync. Bazarr runs at the lowest CPU and disk priority, since syncing decodes the audio. `bazarr-setup` (root oneshot, loopback only) creates the language profiles (Profile 1 `English` as default, Profile 2 `English + French` opt-in per show/movie) and hands Bazarr the Sonarr/Radarr API keys from their `config.xml`. It runs at boot, not on a switch (`restartIfChanged = false`): saving settings makes Bazarr reconnect to the *arrs before it replies, which can take minutes, so it posts each setting once and checks or retries at the next run; `bazarr-search` (timer, 10 min after start) kicks off the first missing-subtitle search, later ones run every 6 h. The web UI is locked on purpose (form login, no password can match): unauthenticated, its page gives the API key to anything on loopback, and the key can set a post-processing command. Use `sudo dots-bazarr profiles|list|set|search|search-all` to manage profiles and trigger per-show/movie searches over loopback without unlocking the web UI. To log in, put the MD5 of a password in sops as `bazarr-ui-password` (`python3 -c 'import getpass,hashlib;print(hashlib.md5(getpass.getpass().encode()).hexdigest())'`) and switch; the user is `admin`. Remove the key to lock it again. Post-processing is pinned off |
| **Audiobookshelf** | loopback only, group `media`, hardened |
| **calibre-web** | loopback only, library at `/mnt/media/books`, uploads disabled. `GOOGLE_BOOKS_API_KEY` (optional) comes from secretspec |
| **MPD** | user service (`home/profiles/linux-desktop.nix`), music at `/mnt/media/music`. Two outputs: PipeWire (default) and a bit-perfect ALSA output from `~/.config/dots-local/mpd.conf` (it names the DAC, so it stays out of the repo; disabled; switch with `mpc enable only 2`, back with `mpc enable only 1`). Clients: rmpc, mpdris2 for media keys |
| **Soulseek imports** | `home/soulseek/default.nix`. Nicotine+ runs `slsk-import` when it finishes a folder (`afterfolder = slsk-import $` in its config). The script moves the folder to `/mnt/media/slsk`, and beets files it into `/mnt/media/music` by MusicBrainz. A folder whose files carry more than one album tag (two albums' "Disc 1" merged by Nicotine+) is split by album (`-g`); one with a single album tag is imported whole, since `-g` would split a compilation without album-artist tags into one album per track artist. What it can't match clearly is filed by the files' own tags (`--quiet-fallback=asis`), but only when every file left has artist and album tags (`scripts/audio-tagged.py`): untagged files filed as-is would land in the library as `_/[id]/00.flac`. The folder is then deleted if all that's left is clutter (text, logs, cue sheets, checksums, playlists, images, PDFs). Anything else, such as untagged audio, a format beets doesn't read, or files left by a failed run, keeps the whole folder in staging, and a notification says so. The log is `~/.local/state/slsk-import.log`. Lyrics come from LRCLIB only: Genius, through beets' shared API key, answered every request with 429 and only slowed imports |
| **music-tidy** | `home/soulseek/tidy.nix`, run by hand. Files the music already in `/mnt/media/music` that beets doesn't know (`beet unimported`), folder by folder, with the same rules as `slsk-import`: split by album only when a folder holds several album tags, and fall back to the files' own tags only when every file has artist and album tags. Folders with untagged files are filed only where MusicBrainz matches, and listed at the end to tag by hand. Then it fetches and embeds missing cover art and fetches lyrics for the whole library |

## Download bufferbloat

`modules/sqm.nix` (`dots.sqm.enable`, `dots.sqm.download`). A download that fills the line built a queue upstream, and everything else waited behind it: on the gigabit line, pings went from 5 ms idle to about 69 ms on average and 221 ms at worst. The gateway's Smart Queues fixed the latency but capped the line at about 730 Mb/s (its CPU can't shape a gigabit), so they're off, and this machine shapes its own downloads instead: incoming internet traffic is redirected to an IFB device (`ifb-sqm`) and shaped with CAKE a little below the line rate, which keeps the queue here, short and fair.

- Only internet traffic is shaped: private source addresses (`dots.sqm.lanSubnets`: the LAN, IoT and guest VLANs, media clients) pass at full speed. Upload stays on the default `fq_codel`; it showed no bufferbloat.
- The rate must sit below the line's real download speed, or nothing improves. Retune it after a plan change: run a speed test with the unit stopped, set `download` to about 95 %, switch, and check that latency under load stays near idle.
- It protects this machine's own traffic. Another device saturating the line still adds latency for everyone.
- `systemctl status dots-sqm`, `tc -s qdisc show dev ifb-sqm` (drops and delays), `sudo systemctl stop dots-sqm` removes the shaping until the next boot or switch.

## VPN namespace

`modules/vpn.nix`, using [VPN-Confinement](https://github.com/Maroka-chan/VPN-Confinement).

```
            tailnet 100.64.0.0/10
                    │  port mappings 8081, 9696
host ─── bridge ────┤
                    ▼
      ┌─ netns "wg" ── WireGuard (Mullvad) ── internet
      │   qbittorrent  :8081   torrent port 51413
      │   prowlarr     :9696
      │   flaresolverr 127.0.0.1:8191
      └─
```

- The namespace uses `/etc/wireguard/mullvad.conf` (not in the repo). The current SOPS file declares only the Restic password; add the Mullvad secret as described in [Secrets](secrets.md), or provision the WireGuard file manually. Until that file exists, the WireGuard namespace services are skipped. `wg-dns` runs before `wg.service` and rewrites its `DNS =` line to Mullvad's resolver `100.64.0.7` so lookups inside the namespace stay in the tunnel.
- IPv6 is disabled inside `wg` after the namespace starts. This fixed uIndex: FlareSolverr solved the Cloudflare challenge, but Prowlarr's follow-up request still failed until both used IPv4.
- `accessibleFrom = [ tailnet ]` routes replies to tailnet clients back out of the bridge instead of into the tunnel.
- A firewall rule drops forwarded traffic to 8081/9696 unless it came in on `tailscale0` — the mappings are tailnet-only, not LAN.
- **qBittorrent** runs as its own system user in group `media`, saves to `/mnt/media/.incoming`, no UPnP, pauses at ratio 2 or after 24 h seeding, `MemoryHigh = 2G`. Web UI binds to the namespace address (`192.168.15.1`) and skips auth only for the host bridge address (`192.168.15.5/32`, with `LocalHostAuth = true` so processes inside the namespace cannot bypass auth); the host reaches it at `http://192.168.15.1:8081`, which is what the bar's `dots-qbt` widget polls.
- **Prowlarr** is hardened with `lib/hardening.nix`.
- **FlareSolverr** gets a browser-friendly variant of the hardening (Chromium needs namespaces and devices) and waits for DNS inside the tunnel before starting.
- **Nicotine+** (`nicotine.service`) runs here too, so Soulseek peer-to-peer traffic leaves through Mullvad and the LAN router's intrusion detection doesn't alert on every download. It's a GUI, so the unit runs as you and takes your session's environment (Wayland display, session bus, theme, `PATH` for `slsk-import`) from the user manager; those are runtime-dir sockets, which work from any namespace. Start it with `nicotine-vpn`, the app launcher entry or the Discover panel (a polkit rule lets you start, stop and restart this unit without sudo); quitting from the window stops it, so `slsk-import` hands each finished folder to your user manager (`systemd-run --user`) to outlive it. A switch doesn't restart it. With the tunnel down it's offline rather than on the LAN. Mullvad forwards no ports, so peers that are also firewalled can't connect to you; most transfers still work. Plain `nicotine` from a terminal still runs outside the tunnel.

Check confinement from inside the namespace:

```fish
sudo ip netns exec wg curl -s https://am.i.mullvad.net/connected
```

Mullvad for the host itself is separate (`modules/mullvad.nix`, the GUI and `dots-vpn` toggle).

## Local LLMs

`modules/llm.nix` + `modules/ollama.nix`. llama.cpp models live in `/var/lib/dots/models`; Ollama stores its models in `/var/lib/ollama`.

| Unit | Model | Port | For |
|---|---|---|---|
| `llama-cpp` | Qwen3.5-9B Q6_K | 8080 | general / coding / maths |
| `llama-qwen4` | Qwen4 35B-A3B Cloudroom 2bit (abliterated) | 8080 | uncensored coding / reasoning — lazy-mmap PLE, q8_0 KV cache, 32k ctx |
| `llama-uncensored` | Huihui Qwen3.5-9B abliterated Q6_K | 8080 | uncensored general |
| `llama-hermes` | Hermes 4 14B IQ4_XS | 8080 | steerable general, 8k context |
| `llama-sec` | WhiteRabbitNeo V3 7B Q5_K_M | 8080 | security |
| `llama-agent` | Qwen2.5-Coder-14B-Instruct Q4_K_M | 8080 | tool calling |
| `llama-gemma` | Gemma 4 12B Q4_K_M | 8080 | general, vision, audio |
| `llama-coder` | Gemma 4 26B-A4B MoE UD-IQ4_XS | 8080 | coding / agentic — q8_0 KV cache, 32k ctx |
| `llama-inkling` | Inkling 2 Mini 26B-A3B looped MoE UD-IQ3_XXS | 8080 | agentic coding (CUDA), 16k ctx — looped layers make it ~3x slower to decode than the other MoEs |
| `llama-bonsai` | Ternary-Bonsai 2.5 27B Q2_0-mtp | 8080 | fast ternary 27B + MTP, 32k ctx |
| `llama-minicpm` | MiniCPM5 15B-A2.5B MoE Q4_K_M | 8080 | fast daily-driver MoE, 32k ctx |
| `llama-fim` | Qwen2.5-Coder-3B Q8_0 | 8012 | llama.vim fill-in-the-middle |
| `ollama` | Qwen3.6 35B-A3B (OMP default), Qwen3.5 9B, Qwen2.5-Coder 14B + 7B, Devstral Small 2 24B, Inkling 2 Mini IQ4_NL (`hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL`); other models on demand | 11434 | local coding agents and trying models quickly |

How they behave:

- **CUDA** build of llama.cpp for every GPU generation nixpkgs targets, downloaded prebuilt from the NixOS CUDA cache (`cache.nixos-cuda.org`, trusted in `modules/llm.nix`). Layer and MoE-expert placement is left to llama-server's `--fit`, which sizes it to the VRAM free when the unit starts; 16k context unless noted, flash attention, `--jinja` chat templates.
- **One at a time.** Every llama unit `Conflicts=` every other llama unit, so starting one stops the last. Before starting, `free-gpu` asks Ollama to unload whatever it holds. Ollama keeps at most one model loaded and drops it after 5 minutes idle.
- **Never at boot.** `wantedBy` is forced empty on all the llama units. Ollama does start at boot, but holds no VRAM until a model is requested.
- **No sudo.** A polkit rule lets your active local session start and stop these units.
- **Sandboxed.** The llama units run as `DynamicUser` with `ProtectHome`, `ProtectSystem=strict`, no capabilities and `MemoryDenyWriteExecute`. GGUF files must be world-readable.
- llama.cpp's model directory is created for your user. Download or copy GGUF files there; the services do not download them. Ollama creates and manages its own model files. It serves a 128k default context (`OLLAMA_CONTEXT_LENGTH`) with a q8 KV cache, spilling what does not fit in VRAM to the CPU.

OMP is the local coding agent. OMP discovers
every Ollama model by itself, and `config/omp/models.yml` also declares the
`llama` provider (`127.0.0.1:8080/v1`) so any active `llama-*` unit works with
`omp --model llama/local`. `config/omp/config.yml` (linked live to `~/.omp/agent/`) gives
every role the Qwen3.6 35B-A3B MoE, falling back to Qwen3.5 9B: Ollama holds
one model at a time, and a second role model would reload on every commit
message or subagent. OMP compacts at 48k tokens, well under Ollama's 128k
context. Pick another model with `omp --model ollama/<name>`.

`omp-local` starts OMP with Qwen3.5 9B, which fits in VRAM and loads fastest.
For the heavier coding model, run `omp --model ollama/devstral-small-2:24b`.

Inkling 2 Mini is loaded via `hf.co/ggml-org/Inkling-2-Mini-GGUF:IQ4_NL` in
`modules/ollama.nix` (using Ollama 0.40.18's bundled `llama.cpp` `b12651`
runner for `inkling2_loop` on Linux, while Ollama's official `inkling-2-mini`
library tag remains Apple silicon MLX-only). Because `inkling2_loop`'s
compute buffer exceeds VRAM at Ollama's 128k global context, `ollama-inkling-alias`
registers a zero-copy `inkling-2-mini` model capped to `num_ctx 16384` and
`num_batch 256` so the other models keep 128k while Inkling fits alongside the
desktop. Launch OMP on it with `omp-inkling` or `omp --model ollama/inkling-2-mini`
(or `ollama run inkling-2-mini`). It is ~17 GB, so expect a CPU/GPU split.
For an Inkling that fits fully in VRAM, use the `llama-inkling` unit (Unsloth
`UD-IQ3_XXS`, ~10.9 GB, CUDA llama.cpp) with `omp --model llama/local`.

```fish
systemctl start llama-coder      # swap models
dots-llm next                    # cycle, same as the bar widget
dots-llm off
gpu-check                        # which llama unit is up + ollama ps
gpu-free                         # stop all llama units, unload Ollama models
```

## Backups

`modules/backup.nix` — restic, `$HOME`, quiesced media/download application state, and (when Secure Boot is enabled) the Secure Boot keys → `/mnt/backup/restic-new`, daily (persistent, up to 1 h random delay).

- Before each run, `pkgs/dots-cli/dots_cli/backups.py` (`dots-restic-snapshot`) records which of Sonarr, Radarr, Prowlarr, qBittorrent, Jellyfin, Audiobookshelf, and calibre-web are active, stops them, and copies their state into root-only `/var/lib/restic-backup-staging`. It restarts only the previously active services before Restic starts, so upload/prune/check time causes no application downtime.
- A failed stop or copy skips Restic and restores the recorded services. Initially inactive services stay inactive. Restic never reads a partially copied staging tree.
- Application databases, configuration, qBittorrent `BT_backup`, and service backup directories are retained; caches, artwork, metadata, and logs are filtered during staging.

- Excludes caches, Steam and other game libraries, replay recordings, flatpak and container storage, Downloads, Trash, and build junk (`node_modules`, `target`, `zig-cache`, `zig-out`, `.venv`, `.direnv`, `__pycache__`).
- Retention: 7 daily, 4 weekly, 6 monthly. Each run checks a random 5 % of pack data.
- Skips cleanly when the backup drive isn't mounted or writable; runs at nice 19, idle I/O.
- Password at `/etc/restic/password`; the unit is skipped (`ConditionFileNotEmpty`) if the file is missing or empty.

For recovery, restore the Restic snapshot to a temporary target, stop the application, then `rsync -aHAX --numeric-ids` its staged directory back to the live path. Staged names match `/var/lib` except `prowlarr`, which restores to `/var/lib/private/prowlarr`; the other six restore to `/var/lib/<staged-name>`. Preserve the staged numeric owners and permissions, and do not restore over a running service.

```fish
sudo systemctl start restic-backups-home
journalctl -u restic-backups-home -e
sudo restic -r /mnt/backup/restic-new -p /etc/restic/password snapshots
```

### Offsite media backup (rclone)

`home/cloud-backup.nix` (`dots.cloudBackup.*`) installs `rclone` and `dots-cloud-backup` (`pkgs/dots-cli/dots_cli/cloud_backup.py`) with a daily user timer (`dots-cloud-backup.timer`, nice 19, idle I/O, `X-SwitchMethod=keep-old` so switches don't interrupt a running upload) that runs `rclone copy` (non-destructive) for non-sensitive media directories (`/mnt/media/music`, `playlists`, `wallpapers`, `books`, `bookD`, `callib`, `papers`, `images` by default) to the configured `gdrive` remote under `dots-backup/`, stopping automatically if remote free space drops below `minFreeGiB` (default 250 GiB). The OAuth refresh token stays outside the repo in `~/.config/rclone/rclone.conf`, and your Google Cloud OAuth `client_id` / `client_secret` can live in SOPS (`rclone-gdrive-client-id` and `rclone-gdrive-client-secret` in `secrets/nixos.yaml`, decrypted to `/run/secrets/` and synced automatically into `rclone.conf` before each run). The timer skips cleanly until `rclone.conf` exists and `/mnt/media` is mounted.

```fish
rclone config                                 # create the 'gdrive' remote once
sops secrets/nixos.yaml                       # add rclone-gdrive-client-id and rclone-gdrive-client-secret
nh os switch ~/dots                           # decrypts them to /run/secrets/
dots-cloud-backup set-client                  # syncs sops client into rclone.conf & reconnects OAuth
dots-cloud-backup status
dots-cloud-backup dry-run
systemctl --user start --no-block dots-cloud-backup
```

## Storage

| Mount | What | Mounted as |
|---|---|---|
| `/` | LUKS, ext4 | |
| `/mnt/media` | exFAT | user:media, group-writable, automount, visible in file managers |
| `/mnt/backup` | Independent exFAT backup drive, configured by its own UUID | root:root `0077`, automount (10 min idle), hidden from file managers |
| `/mnt/pool1` | ext4 spare drive | owned by the user, automount (10 min idle), visible in file managers |

exFAT has no permissions, so ownership comes from mount options. udiskie ignores both external exFAT drives by UUID — they belong to systemd — but still automounts real removable media. `dots-mounts` (the bar's storage alert) reports whether `/mnt/media`, `/mnt/backup` and `/mnt/pool1` are healthy. If the backup drive is replaced, update its UUID in `modules/storage.nix`.

The wallpaper folder (`~/Pictures/wallpapers`) is created in your home directory. Replay captures go to `~/Videos/Replays`. llama.cpp's model files belong in `/var/lib/dots/models`; VM images and installer ISOs use `/var/lib/libvirt/images` and `/var/lib/libvirt/isos`. Restore or download those files separately after reinstalling. Ollama manages models under `/var/lib/ollama` when you start it.

## Flatpak

`home/flatpak.nix` declares remotes, apps and overrides with [nix-flatpak](https://github.com/gmodena/nix-flatpak); its `flatpak-managed-install` user unit applies them (user installation) after each switch. Being a home-manager unit, only your user runs it — the `greeter` user manager never sees it.

- Remotes: Flathub.
- Apps: Foliate, Flatseal, Bottles, F3D, MeshLab, Blender, Simple Scan, Kdenlive, TeXstudio — each **pinned to a commit**, so a switch installs exactly that build. To bump one, `flatpak remote-info --user --log <origin> <appId>`, then paste the commit. Runtimes are whatever the pinned app requires.
- `uninstallUnmanaged`: it **uninstalls any user app that isn't listed** — add apps there, not with `flatpak install`.
- `modules/flatpak.nix` keeps only `flatpak-nvidia-gl`, which installs `GL.nvidia-<driver>` / `GL32.nvidia-<driver>` for the loaded driver (from `/sys/module/nvidia/version`; the name carries the version, so it can't be declared). Old extensions are swept by the weekly `flatpak-prune`.

## hello-page

`modules/hello-page.nix` runs the store-owned source in `pkgs/hello-page` with system Python as your user on `127.0.0.1:8137`. Mutable state stays in `~/the-page`; the sandbox makes home read-only except for the database, config, content, and backups. `hello-page-serve` waits for tailscaled, then publishes it with `tailscale serve --bg --https 443`. Environment overrides go in `/var/lib/secrets/the-page.env`.

## Local terminal email

`home/email.nix` (`dots.email.*`) installs `aerc`, `isync` (`mbsync`), `msmtp`, `notmuch`, `protonmail-bridge`, `w3m` (local-only HTML filter with cookies and remote images off), and `dots-mail` (`pkgs/dots-cli/dots_cli/mail.py`). Generic `aerc` config and vim keybinds live in `config/aerc/`, and `aerc`'s palette follows `themectl` (`config/themes/_templates/aerc.in`). All personal account addresses and hostnames stay outside the repo in `~/.config/dots-local/mail/` (`chmod 600`), with app/bridge passwords stored in SOPS (`mail-gmail-password`, `mail-proton-password`, `mail-custom-password` in `secrets/nixos.yaml`, decrypted to `/run/secrets/` by `sops-nix`, or `pass` if preferred).

- `protonmail-bridge.service` runs headless on loopback (`127.0.0.1:1143` / `1025`), guarded by `ConditionPathExists = %h/.config/protonmail/bridge-v3`.
- `dots-mail-sync.timer` runs `dots-mail sync` every `syncInterval` (default `5min`) at idle CPU/IO priority once `~/.config/dots-local/mail/mbsyncrc` exists, indexes with `notmuch`, and sends a desktop notification on new unread mail.

```fish
dots-mail init        # create ~/.config/dots-local/mail/ templates and ~/Maildir
dots-mail sync        # sync IMAP -> ~/Maildir and index with notmuch
dots-mail status      # bridge state + unread counts per account
aerc                  # open terminal mail client
```

## Music production

`modules/audio.nix` already provides the low-latency foundation (`rtkit`, `threadirqs`, `@audio` `rtprio 95` / `memlock` 4 GiB, `/dev/cpu_dma_latency`, and `pw-jack` via `pkgs.pipewire.jack`). `home/music-prod.nix` (`dots.musicProd.enable`) adds:

- **Native Linux DAWs & plugins:** REAPER, Bitwig Studio, Vital, Surge XT, LSP Plugins, Dragonfly Reverb, and Cardinal, with `CLAP_PATH` / `LV2_PATH` / `VST3_PATH` / `VST_PATH` exported so DAWs discover them automatically.
- **Tuned Windows DAW & VST bridge (`dots-daw`, `pkgs/dots-cli/dots_cli/daw.py`):** `wineWow64Packages.stagingFull`, `winetricks`, `wineasio`, `yabridge`, and `yabridgectl`. Launches FL Studio prefixes with `WINEFSYNC=1`, `WINEESYNC=1`, DXVK (GPU-accelerated plugin GUIs), and `pw-jack` (`PIPEWIRE_LATENCY=128/48000`).

```fish
dots-daw init fl                        # create a tuned win64 prefix (vcrun2019, corefonts, dxvk, wineasio)
dots-daw run fl ~/Downloads/flstudio.exe
dots-daw launch fl                      # auto-locate and launch FL Studio (also in Fuzzel / app launchers)
dots-daw vst-sync ~/.local/share/dots-daw/fl/drive_c/Program\ Files/Common\ Files/VST3
dots-daw status
```

## Canary tripwires

`modules/canary.nix` (`dots.canary.*`) provides native Canarytokens / OpenCanary-style intrusion detection and persistence monitoring for the OS and LAN:

- **OS file tripwires:** Kernel audit rules (`security.audit.rules`, key `dots_canary`) watch decoy files (`~/.ssh/id_rsa_prod`, `~/.config/dots-canary/aws-prod.env`, `~/.config/dots-canary/passwords.kdbx`, automatically excluded from Restic backups) and log the exact PID, UID, executable, and path to journald.
- **Persistence integrity monitoring (`dots.canary.watchPersistence`):** Kernel audit rules (key `dots_canary_persist`) watch `~/.config/systemd/user`, `~/.local/share/systemd/user`, `~/.config/autostart`, `~/.config/fish/conf.d`, `/etc/systemd`, and `/var/lib/systemd/linger`. On any write (debounced), on login, and every 10 minutes, `dots-canary-persist` checks those directories, shell startup files, `/etc/cron*`, and the `/nix/store` read-only mount, alerting immediately on any regular file or non-`/nix/store` symlink. Intentional local entries can be allowlisted via `dots.canary.allowedPersistencePaths` or one path per line in `~/.config/dots-local/canary-persist-allow`.
- **LAN honeypot:** `dots-canary.service` (sandboxed static system user `dots-canary`, LAN/loopback-only egress unless `webhookUrlFile` is set) listens on decoy TCP ports `2222` (fake SSH), `8888` (fake HTTP 401 admin), and `3389` (RDP) opened only on `dots.lanInterface`.
- **Alerts:** Broadcast over `/run/dots-canary/alerts` to `dots-canary-notify.service` for urgent desktop notifications (`notify-send -u critical`), logged to `journalctl -u dots-canary` (and `journalctl --user -u dots-canary-notify`), and optionally POSTed to an ntfy or Discord webhook via `dots.canary.webhookUrlFile` (e.g. `/run/secrets/canary-webhook` loaded via `LoadCredential`).

```fish
dots-canary status        # show decoy files, persistence status, LAN ports, and recent alerts
dots-canary audit         # run a full persistence & /nix/store read-only mount audit
dots-canary verify-store  # run nix-store --verify --check-contents at idle priority
dots-canary test          # trip one file decoy and one port decoy to verify alerting
```

## Containers and VMs

- **Docker** runs rootless; `DOCKER_HOST` points at the user socket. Not started at boot.
- **Podman** is available alongside.
- **libvirt**: `qemu:///system`, images under `/var/lib/libvirt/images` and installer ISOs under `/var/lib/libvirt/isos`; virt-manager is preconfigured (autoconnect to system, SPICE, host-passthrough CPU, qcow2). Your user isn't in the `libvirtd` group, so connecting to `qemu:///system` goes through a polkit password prompt. Restore VM images and ISOs manually after reinstalling.
