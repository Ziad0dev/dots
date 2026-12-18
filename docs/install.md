# Getting started

## Pick an output

| You have | Build | Profile |
|---|---|---|
| The desktop (or a fork of it) | `nixosConfigurations.nixos` | desktop: Hyprland + everything in `modules/` |
| Headless `x86_64-linux` with Nix | `homeConfigurations."ziad0dev@linux"` | minimal: shell, editors, CLI tools |
| Graphical `x86_64-linux` with Nix | `homeConfigurations."ziad0dev@linux-desktop"` | desktop home profile without the NixOS system layer |

`username` is set once at the top of `flake.nix`; hostnames are per output.

## Automated install on a new machine (`dots-install`)

Boot any stock UEFI NixOS live ISO (x86_64 or ARM64), or open a terminal on macOS with Nix installed, and run:

```bash
nix --extra-experimental-features 'nix-command flakes' run github:Ziad0dev/dots#install
```

You can also run it locally from a checkout via `nix run .#install` or `python3 -I scripts/dots-install.py`.

What it does:

1. **Disk detection (NixOS):** lists writable disks, auto-ranks unmounted non-Windows **M.2 NVMe SSDs** as the default (`Enter` picks it; pass `--disk` or type another choice to override), checks UEFI boot, refuses mounted disks and Windows disks (unless `--allow-windows` is passed), and requires typed confirmation (`yes, wipe <disk>`) unless `--yes` is set.
2. **Hardware & architecture detection:** detects `x86_64-linux`, `aarch64-linux`, or `aarch64-darwin`, GPU (`nvidia`, `amd`, `intel`, or `generic`), default network interface (`dots.lanInterface`), and form factor (laptop enables Bluetooth), and resolves the disk's stable `/dev/disk/by-path/` symlink.
3. **1-to-1 dots parity:**
   - **x86_64 NixOS:** scaffolds `hosts/<hostname>/{disk.nix,configuration.nix,hardware-configuration.nix,system.nix}` importing `hosts/common/desktop.nix` (shared with `hosts/nixos/configuration.nix` so new machines stay 1-to-1 with `dots`) and `lib/disko.nix` (ESP + LUKS2 + btrfs subvolumes by default; `--impermanence` opts into root-on-tmpfs + `/persist`).
   - **ARM NixOS (`aarch64-linux`):** same desktop setup, automatically switching off x86_64-only pieces (CachyOS kernel/ananicy, DaVinci Resolve, Superwhisper, Rex, and x86-only flake packages) in favor of `linuxPackages_latest` and native ARM packages.
   - **macOS (`aarch64-darwin`):** skips disk formatting, clones `~/dots`, optionally scaffolds `hosts/<hostname>/darwin.nix` importing `hosts/darwin/default.nix`, and runs `darwin-rebuild switch` (or `nix run nix-darwin -- switch` on first install).
4. **Install & handoff (NixOS):** formats and mounts via `disko`, runs `nixos-install --no-root-passwd`, sets the login password (or writes the yescrypt hash to `/persist/var/lib/dots/user-password.hash` with `--impermanence`), optionally restores `--age-key`, and copies the updated repo to `/mnt/home/<user>/dots` so `nh os switch ~/dots` works on first boot.

Useful flags:

- `--hostname NAME`, `--disk /dev/...`, `--gpu auto|nvidia|amd|intel|generic`, `--lan-interface IFACE`, `--timezone ZONE`, `--swap 8G`
- `--impermanence`: opt into root-on-tmpfs + `/persist`
- `--age-key FILE`: install the SOPS host age key into `/var/lib/sops-nix/key.txt` (or `/persist/...`)
- `--dry-run` / `--scaffold-only`: detect hardware and generate `hosts/<hostname>/` without wiping or installing
- `--repo DIR`: use an existing local checkout instead of cloning from GitHub
- `--yes`, `--disk-password-file FILE`, `--user-password-file FILE`, `--reboot`: unattended installs (or `DOTS_YES=1`, `DOTS_DISK_PASSWORD`, `DOTS_USER_PASSWORD` env vars)

## NixOS (manual)

```fish
git clone https://github.com/Ziad0dev/dots ~/dots
cd ~/dots
nixos-generate-config --show-hardware-config > hosts/nixos/hardware-configuration.nix
sudo nixos-rebuild build --flake /home/ziad0dev/dots#nixos
sudo nixos-rebuild switch --flake /home/ziad0dev/dots#nixos
```

The encrypted SOPS file is in the repo; restore the host age key to `/var/lib/sops-nix/key.txt` before switching so secrets decrypt at boot. See [Secrets](secrets.md).

After the first switch, `nh` takes over (`update` in fish). See [Workflow](workflow.md).

### Machine-specific values

The desktop output is built for one box. On anything else, go through this list before switching — most of these fail soft (`nofail` mounts, units that aren't autostarted), but not all.

| Where | Value | Why it matters |
|---|---|---|
| `hosts/nixos/hardware-configuration.nix` | initrd modules, microcode | Replace wholesale (or use nixos-facter) |
| `hosts/nixos/disk.nix` | system disk by `/dev/disk/by-id`, LUKS/swap layout | See [Reinstalling the desktop](#reinstalling-the-desktop) |
| `hosts/nixos/configuration.nix` | `hardware.nvidia` block (`nvidia_cachyos-bore`) | NVIDIA + CachyOS kernel only; drop on other GPUs |
| `hosts/nixos/configuration.nix` | timezone, locale, `dots.greeter.theme` | |
| `modules/kernel.nix` | `boot.kernelPackages = linuxPackages_cachyos-bore` | Kernel choice lives here, not in the host |
| `modules/storage.nix`, `modules/media.nix` | Independent exFAT backup and media drives by UUID | `nofail`, so missing drives don't block boot; confirm each UUID still belongs to the intended drive |
| `hosts/nixos/configuration.nix` | `dots.lanInterface = "enp5s0"` | Jellyfin, Soulseek, and mDNS ports are opened on this interface only |
| `hosts/nixos/configuration.nix` | `dots.recording.monitor = "DP-1"` | Replay buffer captures nothing if the output doesn't exist (manual recordings take the focused output) |
| `modules/performance.nix` | `cpuProfile` | RAPL PL1 comes from the CPU's own rating; `/var/lib/dots/cpu-power-limit.env` (`PL1_WATTS`, `PL2_WATTS`, not in the repo) overrides it |
| `~/.config/dots-local/hypr/monitors.lua` (not in the repo); workspace → monitor rules in `config/hypr` | monitor profiles | Outputs without a profile fall back to `preferred/auto` |
| `~/.config/dots-local/mpd.conf`, `~/.config/wireplumber/wireplumber.conf.d/` (not in the repo); udiskie ignore list in `home/profiles/linux-desktop.nix` | DAC output and profile, drive UUIDs | |
| `modules/vpn.nix` | qBittorrent `AuthSubnetWhitelist`, Mullvad DNS | |
| `modules/hello-page.nix` | expects `~/the-page/{data.db,config.json,content}` | Skipped (`ConditionPathExists`) when the database isn't there; code ships in `pkgs/hello-page` |

### Files that must exist out-of-band

Plaintext secret values stay out of Git and the Nix store. The desktop's encrypted SOPS file is tracked at `secrets/nixos.yaml`; only the age key has to be restored by hand. See [Secrets](secrets.md).

| Path | Used by | Notes |
|---|---|---|
| `/var/lib/sops-nix/key.txt` | `sops-nix` | Host age private key; restore separately with root-only permissions |
| `/etc/restic/password` | `sops-nix`, `modules/backup.nix` | Generated from the encrypted SOPS file; backup unit refuses to start if empty |
| `/etc/wireguard/mullvad.conf` | `modules/vpn.nix` | Optional until the Mullvad secret is added; `wg-dns` rewrites its `DNS =` line on start |
| `/var/lib/secrets/the-page.env` | `modules/hello-page.nix` | Optional (`-` prefix) |
| `~/.password-store` | `pass`, `secretspec`, `pass-secret-service` | `pass init <gpg-id>` |
| `/var/lib/dots/models/*.gguf` | `modules/llm.nix` | Copy or download manually; llama.cpp units are on-demand and need world-readable models |
| `/var/lib/ollama/` | `modules/ollama.nix` | Created and populated by Ollama when used |
| `~/.local/share/voxtype/models/ggml-*.bin` | `voxtype` | Create the directory and install a whisper.cpp model for dictation |
| `/var/lib/libvirt/images/` and `/var/lib/libvirt/isos/` | `modules/virt.nix` | Directories are created by the system; restore VM disks and ISOs manually |
| `~/Pictures/wallpapers/` | `themectl bg`, wallpaper picker | Created by Home Manager; restore your wallpaper files manually |

Also: `sudo tailscale up` once — Jellyfin's remote access, the qBittorrent/Prowlarr port mappings and `hello-page-serve` all ride the tailnet.

### First login

The first activation renders `dots.theme` (oxocarbon), so the session starts themed. Pick another with `themectl set kanagawa` — see [Theming](theming.md).

## Disk layout (`lib/disko.nix`) and testing in a VM

`lib/disko.nix` defines the single-disk layout (ESP + LUKS2 + btrfs subvolumes; with `impermanence = true`, `/` is a tmpfs and state lives in `/persist`), referenced by `hosts/nixos/disk.nix` (`useDisko = false` on the existing install) and `hosts/vm/default.nix`.

`nixosConfigurations.vm` boots the minimal config in a NixOS VM test (`tests/vm.nix`):

```fish
nix build .#checks.x86_64-linux.vm -L
```

## Standalone Home Manager (`x86_64-linux`)

```fish
git clone https://github.com/Ziad0dev/dots ~/dots
nix run github:nix-community/home-manager -- switch --flake ~/dots#ziad0dev@linux
```

Rebuild afterwards with `home-manager switch --flake ~/dots#ziad0dev@linux` — the base profile enables `programs.home-manager`, so the CLI is on PATH. `update` expands to `nh home switch -c ziad0dev@linux` (the output you switched to), and home-manager installs nh.

On a fresh upstream Nix install, prefix with `nix --extra-experimental-features 'nix-command flakes'` until flakes are enabled.

### Cloned somewhere other than `~/dots`

Set both options — one is a NixOS option, the other a home-manager option:

```nix
dots.repoPath = "/path/to/dots";                               # NixOS, drives nh's flake path
home-manager.users.<you>.dots.repoPath = "/path/to/dots";      # HM, drives live links and checkout-aware commands
```

For standalone home-manager, `mk.home` takes a `repoPath` argument. Scripts get the path baked in at build time, so nothing else needs it.

### Live config from the checkout

Linked configs come from the flake source in the store by default, so they need no checkout at runtime and roll back with the generation. Set `dots.liveConfig = true` to link `config/` from `repoPath` instead when immediate edits matter more than rollback — see [Architecture](architecture.md#live-config-dotslink-and-dotsliveconfig).
