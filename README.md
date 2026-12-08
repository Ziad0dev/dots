<p align="center">
  <img src=".github/assets/banner.svg" alt="dots" width="100%">
</p>

<p align="center">
  <a href="https://nixos.org"><img src="https://img.shields.io/badge/NixOS-unstable-5277C3?style=flat-square&logo=nixos&logoColor=white&labelColor=161616" alt="NixOS unstable"></a>
  <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-Lua_config-33b1ff?style=flat-square&labelColor=161616" alt="Hyprland"></a>
  <a href="https://quickshell.org"><img src="https://img.shields.io/badge/bar-Quickshell-be95ff?style=flat-square&labelColor=161616" alt="Quickshell"></a>
  <img src="https://img.shields.io/badge/targets-nixos_%C2%B7_home--manager-ee5396?style=flat-square&labelColor=161616" alt="targets">
  <a href="https://github.com/Ziad0dev/dots/commits/main"><img src="https://img.shields.io/github/last-commit/Ziad0dev/dots?style=flat-square&labelColor=161616&color=42be65" alt="last commit"></a>
</p>

<p align="center">
  <a href="https://github.com/Ziad0dev/dots/wiki"><b>Wiki</b></a> ·
  <a href="docs/install.md">Install</a> ·
  <a href="docs/desktop.md#keybinds">Keybinds</a> ·
  <a href="docs/theming.md">Themes</a> ·
  <a href="docs/troubleshooting.md">Troubleshooting</a>
</p>

One flake for an `x86_64-linux` NixOS + Hyprland desktop and standalone home-manager. Config under `config/` is linked from the Nix store by default, so edits and rollbacks follow configuration generations; `dots.liveConfig = true` opts into live checkout links. `themectl` recolours the whole session — bar, borders, terminal, lock screen, login greeter, editor — in one command.

## Highlights

| | |
|---|---|
| **Desktop** | Hyprland (Lua config), a heavily reworked [Quickshell](https://quickshell.org) bar inside a Caelestia-style screen frame its panels melt out of, with launcher, overview and control panel, Quickshell lock screen, custom SDDM greeter |
| **Themes** | 46 palettes, 13 app templates, live switching with `themectl set <name>` — no rebuild, no git diff |
| **Hardware** | CachyOS kernel via chaotic-nyx, NVIDIA open driver, 10-bit HDR, RAPL/EPP tuning; machine-specific values (display modes, power limits, device names) live outside the repo |
| **Services** | Jellyfin with NVENC, a WireGuard-confined download stack, local LLMs on llama.cpp (CUDA), restic backups |
| **Dev** | System + user toolchains, direnv + nix-direnv, strict AI lint & Pyright gates (`scripts/ai-lint.py`), disposable test VM |
| **Offline** | Kiwix library (Wikipedia, medicine, survival and repair guides, books), a planet map, Open WebUI that can search the library, and an archive to rebuild the machine with no internet — see [offline](docs/offline.md) |
| **Portable** | Same flake builds `nixos`, `vm` and `x86_64-linux` home-manager profiles — see [architecture](docs/architecture.md) |

## Install

```sh
git clone https://github.com/Ziad0dev/dots ~/dots
cd ~/dots
sudo nixos-rebuild build --flake ~/dots#nixos
sudo nixos-rebuild switch --flake ~/dots#nixos
```

Edit `flake.nix` first — `username` is in `outputs` — and replace `hosts/nixos/hardware-configuration.nix` with your own. The desktop output is built for one machine: [Getting started](docs/install.md) lists every value to change and the files that must exist out-of-band.

For later rebuilds, after adding any new files to Git:

```sh
git add -A && nh os switch 
```

`git add` is required — untracked files are invisible to the flake.

## Themes

<p align="center">
  <img src=".github/assets/themes.svg" alt="theme palettes" width="100%">
</p>

```sh
themectl set kanagawa     # or SUPER + CTRL + SHIFT + Space for the picker
```

Adding one is a directory with a `colors.sh` — [Theming](docs/theming.md).

## Keys you'll want first

| | |
|---|---|
| `SUPER + Return` | terminal |
| `SUPER + D` / `SUPER + A` | launcher / overview |
| `SUPER + V` | dictation (whisper.cpp) |
| `SUPER + SHIFT + V` | clipboard history |
| `SUPER + CTRL + SHIFT + Space` / `SUPER + E` | theme / wallpaper picker |
| `SUPER + ALT + R` → `SUPER + SHIFT + R` | arm replay buffer → save last 5 min |
| `Print` | region screenshot → annotate |
| `SUPER + Escape` | lock |

The rest: [Desktop → keybinds](docs/desktop.md#keybinds).

## Layout

```
flake.nix     inputs and x86_64-linux outputs (nixos, vm, homeConfigurations)
hosts/        nixos/ · vm/
modules/      system config, one file per concern
home/         home-manager: profiles/ + one module per app
config/       app config, linked from the Nix store by default
pkgs/         offline stack, superwhisper, hello-page, lkml-tracker, nyxt
scripts/      CLI tools, themectl, validation and AI lint gates
docs/         documentation — also published as the wiki
```

## Documentation

Everything past this README lives in [`docs/`](docs/README.md), mirrored to the [wiki](https://github.com/Ziad0dev/dots/wiki) on every push.

[Getting started](docs/install.md) · [Workflow](docs/workflow.md) · [Architecture](docs/architecture.md) · [System modules](docs/modules.md) · [Services](docs/services.md) · [Desktop](docs/desktop.md) · [Theming](docs/theming.md) · [Development](docs/development.md) · [Scripts & commands](docs/scripts.md) · [Troubleshooting](docs/troubleshooting.md) · [Nix cheatsheet](docs/nix-cheatsheet.md)

## Credits

- **Quickshell bar** — a fork of [HANCORE-linux/quickshell-dots](https://github.com/HANCORE-linux/quickshell-dots) (MIT, see [`config/quickshell/rise/LICENSE`](config/quickshell/rise/LICENSE)).
- **Animation presets, screen shaders and per-site Zen styles** — from [dusky](https://github.com/dusklinux/dusky) (MIT, see the `LICENSE` in `config/hypr/animations/`, `config/hypr/shaders/` and `config/zen/sites/`).
- **Theme palettes and bundled wallpapers** — largely adapted from [omarchy](https://github.com/basecamp/omarchy) (MIT) and the HANCORE-linux theme repos (MIT); original artwork belongs to its authors.
- Built on [chaotic-nyx](https://github.com/chaotic-cx/nyx), [home-manager](https://github.com/nix-community/home-manager), [VPN-Confinement](https://github.com/Maroka-chan/VPN-Confinement) and [nh](https://github.com/nix-community/nh).
