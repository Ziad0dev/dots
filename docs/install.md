# Getting started

## Pick an output

| You have | Build | Profile |
|---|---|---|
| The desktop (or a fork of it) | `nixosConfigurations.nixos` | desktop: Hyprland + everything in `modules/` |
| Headless `x86_64-linux` with Nix | `homeConfigurations."ziad0dev@linux"` | minimal: shell, editors, CLI tools |
| Graphical `x86_64-linux` with Nix | `homeConfigurations."ziad0dev@linux-desktop"` | desktop home profile without the NixOS system layer |

`username` is set once at the top of `flake.nix`; hostnames are per output.

## NixOS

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
| `hosts/nixos/configuration.nix` | timezone, locale, `dots.sddm.theme` | |
| `modules/gaming.nix` | `boot.kernelPackages = linuxPackages_cachyos-bore` | Kernel choice lives here, not in the host |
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
| `~/Games/` | Steam library, if configured in Steam storage settings | Created by Home Manager; Steam also supports its home-directory default |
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
