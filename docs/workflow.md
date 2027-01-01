# Workflow

## The loop

```fish
cd ~/dots
# edit
git add -A
update                      # nh os switch 
```

`git add -A` is not optional. The flake is evaluated from git, so an untracked file is invisible and you end up debugging a version of the repo that doesn't exist.

## What needs a rebuild

| You edited | Takes effect |
|---|---|
| Anything under `config/` that is linked (hypr, nvim, ghostty, tmux, quickshell, yazi, mpv, …) | Rebuild by default. With `dots.liveConfig = true`, restart the app or reload it instead |
| `config/quickshell/rise/**` | Rebuild by default. In live mode, Quickshell reloads QML on save; `dots-shell restart` if it wedges. Only live mode runs the bar's helper scripts straight from the repo |
| `config/themes/*/colors.sh`, `config/themes/_templates/*.in` | Rebuild by default. In live mode, `themectl reload` — no rebuild. Exception: the theme baked into the greeter, see below |
| `config/quickshell/greeter/**`, or the theme named by `dots.greeter.theme` / `dots.theme` | Rebuild — the greeter package is generated at build time |
| `scripts/*.sh` | Rebuild. `themectl`, `dots-compat` (all `dots-*` shims), `voxtype` and the wallpaper helpers are packaged with `writeShellApplication`; the thing on PATH is a store copy. The git hook runs from the repo |
| Any `.nix` file | Rebuild |

In live mode, a switch that prints `PATHS +0, -0` after a `config/`-only change is expected — no store path moved. Pure mode copies the changed config into a new store path.

## Rebuilding

| Command | Use |
|---|---|
| `update` | `nh os switch` — build, diff, activate |
| `nh os test` | Activate without a boot entry; reverts on reboot |
| `nh os boot` | Next boot only — kernel and driver bumps |
| `nh os build` | Build and show the diff, change nothing |
| `nh os switch -n ` | Dry run |
| `nh os rollback` | Back one generation |
| `nh os info` | List generations |

The boot menu keeps three generations (`configurationLimit = 3`, sized for the 200 MiB ESP). Hyprland is the only session, so the boot menu is the rescue path.

## Updating

| Command | Does |
|---|---|
| `upall` | `nh os switch -u ` — bump every input, then switch |
| `nh os switch -U chaotic` | Bump nixpkgs and the CachyOS bits together |
| `flakeup` | `nix flake update --flake ~/dots`, no switch |

`nixpkgs` follows `chaotic/nixpkgs`. `nix flake update nixpkgs` is therefore always a no-op — nixpkgs moves when chaotic moves. Keeping `nixpkgs` coupled to `chaotic` preserves Chaotic's binary cache for the CachyOS kernel and NVIDIA driver.

The bar's update indicator (`UpdateWidget.qml`) runs `dots-update-available` every 15 minutes, which fetches `origin/main` to detect cached commits ahead of local `HEAD` and checks for open PRs that are ready to merge. Clicking it runs `dots-update`, which opens a floating terminal to fast-forward `git pull --ff-only origin main` (when `origin/main` is ahead) and run `nh os switch`. `dots-updates` separately compares the locked chaotic rev against chaotic-nyx's `HEAD` (cached for an hour).

### Security updates & CVEs

- **CVE audit**: `bash scripts/audit.sh vulns` runs an advisory `vulnix` scan (CVSS ≥ 7) against `/run/current-system`, or against the evaluated flake derivation before switching with `DOTS_VULNS_TARGET=flake bash scripts/audit.sh vulns`. CI runs the flake scan daily and on every `flake-update.yml` PR.
- **Third-party flake diff audit**: `python3 -I scripts/flake-audit.py` fetches GitHub compare diffs for changed non-nixpkgs inputs in `flake.lock`, runs a deterministic supply-chain heuristic scan, and reviews each diff via `agy` (`gemini-4-neon-medium` by default) or a local LLM (`--backend local`, e.g. `llama-sec` / `llama-coder`).
- **Urgent CVE fast-path**: bump `chaotic` first (`nh os switch -U chaotic`). If a critical fix has landed in `nixos-unstable-small` or upstream before `chaotic/nixpkgs` advances, add a self-expiring version/hash override in `lib/overlays.nix` (or temporarily pull a leaf package from `nixos-unstable-small`) rather than decoupling the main `nixpkgs` input.

## Commit checks

`home/git-hooks.nix` points `core.hooksPath` at `scripts/git-hooks/` on every home-manager activation. The pre-commit hook runs:

1. Every `./….nix` path referenced from `flake.nix` exists **and is tracked**.
2. No legacy `hyprctl dispatch …` strings under `config/` — they exit 0 and silently do nothing under the Lua config.
3. `nix eval` of every output that produces an activation package. It also refuses any tracked `secrets/*` file that is not SOPS ciphertext.
4. `statix check .` (config in `statix.toml`) and `deadnix --fail -L .`.
5. `scripts/privacy-check.sh`: no tracked file names the machines' hardware (GPU/CPU/drive models, memory sizes, serial numbers, monitor modes). A line that has to can end in `privacy: allow`.
6. `scripts/command-check.py`: every program the bar's QML and the Hyprland binds run is installed by the configuration being committed (it builds the desktop's system and user profiles; skipped in CI and on machines without the bar). A deliberately optional one goes in its `OPTIONAL` list or behind `command -v`.
7. `scripts/docs-check.py`: every repo path in backticks in `docs/` and `README.md` exists, and every bare file name ending in .nix or .qml is a file somewhere in the repo.
8. `nixfmt --check` on every tracked `.nix` file (as the security audit does), and the evals above run with `abort-on-warn`, so a renamed option fails the commit.
9. `scripts/ai-lint.py --strict` (via `scripts/audit.sh ai`, configured in `pyproject.toml`): enforces **0 violations** across strict Pyright typing, Ruff complexity/branch ceilings (`max-complexity = 6`, `max-branches = 6`), bans `Any` / `# type: ignore` / `# noqa` / QML `property var` / Nix `tryEval`, enforces thin-wrapper Bash budgets (`<= 80` LOC), QML `pragma ComponentBehavior: Bound`, and `<350`-LOC file limits.

The commit-msg hook runs the same privacy check on the commit message.

`git commit --no-verify` skips it when you're committing a known-broken WIP.

`nix fmt` runs nixfmt-tree over the repo.

## Cleanup that runs on its own

| What | Where |
|---|---|
| Store GC: keep 3 generations and anything newer than 4 days | `programs.nh.clean` in `modules/dev.nix` |
| Store dedup | `nix.optimise.automatic` |
| journald capped at 512 MiB / 1 month | `modules/performance.nix` |
| Coredumps capped at 1 GiB | `modules/cleanup.nix` |
| Thumbnails 60 d, Trash / mpv / nvidia / cpptools caches 30 d | `home/cleanup.nix` (user tmpfiles) |
| Unused flatpak runtimes, weekly | `home/cleanup.nix` |
| Quickshell picker thumbnails unused for 30 d, weekly | `home/quickshell-rise/services.nix` |

`nix.gc.automatic` is deliberately absent on NixOS — two collectors racing is worse than one, and nh's understands boot and home-manager generations. (The Mac has no nh, so it uses `nix.gc`.)

## Declarative things that aren't Nix packages

| Thing | Declared in | Applied by |
|---|---|---|
| Flatpaks and remotes | `home/flatpak.nix` | nix-flatpak's `flatpak-managed-install` after each switch — installs the pinned commits, **uninstalls what isn't listed** |
| Obsidian vault, plugins, hotkeys | `home/obsidian/default.nix` | home-manager |
| Zen `userChrome.css` / `userContent.css` | `config/zen/` | `config/zen/zen-theme-link.sh`, run by hand once per profile |
| Git hooks | `scripts/git-hooks/` | `home/git-hooks.nix` activation |

## Docs, wiki and README assets

| Thing | Source | Regenerate |
|---|---|---|
| Twice-weekly `flake.lock` PR | `.github/workflows/flake-update.yml` | automatic on Mondays and Thursdays, or from the Actions tab (reuses the open PR branch). A PR the workflow opens can't trigger other workflows, so it runs `check.yml`, `security.yml` and (on pass) `cache.yml` on the PR itself; when all three pass, it comments and auto-merges into `main` so local `git pull && nh os switch` pulls prebuilt binaries from Cachix |
| Binary cache (`ziad0dev-dots.cachix.org`) | `.github/workflows/cache.yml` | automatic on pushes to `main` (ignoring docs), after passing `flake-update.yml` PRs, or from the Actions tab; builds and pushes free, redistributable `.#cache-targets` (`x86_64-linux`) |
| Wiki | `docs/*.md` | automatic — `.github/workflows/wiki.yml` runs on pushes touching `docs/`, and on demand from the Actions tab |
| CodeQL scans | `.github/workflows/codeql.yml` | automatic on pushes, PRs and weekly. It replaces GitHub's default setup (switch that off under Settings › Code security, or the uploads clash) so it can skip the bar's QML JavaScript libraries: their `.pragma library` line isn't JavaScript. A new `.js` file starting with `.pragma` goes in its `paths-ignore` |
| Banner and theme gallery | `config/themes/*/colors.sh` | `python3 .github/scripts/gen-assets.py` after adding or editing a theme, then commit `.github/assets/*.svg` |
| Wiki preview, locally | `docs/*.md` | `python3 .github/scripts/wiki.py docs /tmp/wiki --repo Ziad0dev/dots` |

A new file in `docs/` becomes a wiki page named after its `# Title`; add it to `PAGES` and `SIDEBAR` in `.github/scripts/wiki.py` to control the name and where it sits in the sidebar. Relative links between docs become wiki links, links elsewhere in the repo become GitHub URLs.

