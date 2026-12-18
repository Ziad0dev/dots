# Theming

One palette file per theme, a directory of templates, and `themectl` to render one into the other. Switching themes writes only to `~/.local/state/dots/` — never into the repo, so it never shows up in `git status`.

## Using it

```fish
themectl list                 # 46 themes
themectl set kanagawa
themectl set auto             # palette from the current wallpaper (matugen)
themectl set auto ~/x.jpg     # …or from a given image
                              # while auto is current, themectl bg … re-derives it
themectl next                 # / prev — alphabetical, wraps
themectl current
themectl reload               # re-render the current theme (after editing a template)
themectl render               # same files, but no app reloads and no wallpaper change

themectl save mydesk          # the live desktop (palette, wallpaper, gaps/rounding/…) as a new theme
themectl export ryu           # ryu.dots-theme.tar.gz in the current directory
themectl import x.dots-theme.tar.gz [name]

themectl bg                   # print current wallpaper
themectl bg next              # / prev — cycles ~/Pictures/wallpapers
themectl bg set ~/Pictures/wallpapers/x.jpg
```

Or: `SUPER + CTRL + SHIFT + Space` (theme picker), `SUPER + SHIFT + T` (next theme), `SUPER + E` (wallpaper picker), `SUPER + CTRL + E` (next wallpaper).

themectl is in every profile (`home/themectl.nix`), so the minimal one's prompt, fzf, tmux, Neovim and btop are themed too.

A fresh home gets `dots.theme` (oxocarbon) on its first activation, so nothing starts unstyled. With `dots.liveConfig = false` the rendered files and links point into the generation's store path, so every switch also runs `themectl render`.

## What `themectl set <name>` does

1. Sources `config/themes/<name>/colors.sh` (or `theme.sh`), computes five derived colours, and renders every `config/themes/_templates/*.in` into `~/.local/state/dots/theme/`.
2. Records the name in `~/.local/state/dots/theme/current`.
3. Points `~/.local/state/dots/shell/current/` at the palette, wallpaper directory, preview and background — what Quickshell and the lock screen read.
4. Writes `/var/lib/dots-theme/greeter.json` for the login greeter (if the directory is writable).
5. Links or copies the rendered Kvantum and GTK files into place, and concatenates `config/zen/sites/*.css` into `zen-sites.css`.
6. If the theme ships a `wallpaper.*`, sets it before reloading anything, so the wallpaper's reveal starts as the bar and apps recolour (the desktop changes in one motion, as in Omarchy 4.5). On a switch to another theme (not `reload`), its intro plays first if it has one (below).
7. Reloads: Ghostty (`SIGUSR2`), Quickshell (`theme reload` over IPC), GTK (theme name bounce), btop (`SIGUSR2`), tmux, dunst (sway only), Hyprland, swayosd. Zen reads its CSS only at startup.

## Palette format

`config/themes/<name>/colors.sh` — sourced by bash, so plain `key="#rrggbb"` lines. All 47 keys are expected:

| Group | Keys |
|---|---|
| Terminal | `background` `foreground` `cursor` `accent` `selection_foreground` `selection_background` |
| ANSI | `color0` … `color15` |
| Short aliases | `bg` `fg` |
| base16 | `base00` … `base0F` |
| Named | `red` `green` `yellow` `blue` `magenta` `cyan` `pink` |

Nothing else may be set: themectl sources the file, so it refuses any line that isn't one of these keys (or `border`) set to `"#rrggbb"`, before sourcing it. This matters for themes from `themectl import`.

Optional: `border` — the Hyprland active border becomes `color0 → border → color0` (fading out at both ends) instead of the default `color0 → color1`, and the Quickshell frame rim and lock-screen band use it blended 55 % toward `background` instead of `color1`.

The Quickshell bar and lock screen take their muted text from `color8` but lift it toward `foreground` until it reaches a 4.5:1 contrast against `background` (`Palette.js`) — terminal "bright black" is often far darker (oled: 1.85:1).

themectl adds five derived colours — `dim`, `muted` (foreground blended 35 % / 60 % toward background), `surface` (background 8 % toward foreground), `accent_dim` and `accent_container` (accent blended 25 % / 72 % toward background). Several palettes have `base03 == base04 == base05`; templates that need a readable grey ramp should use these instead.

Other files in a theme directory:

| File | Used by |
|---|---|
| `wallpaper.{jpg,jpeg,png,webp}` | set on `themectl set`; baked (blurred) into the greeter when this theme is `dots.greeter.theme` |
| `preview.png` / `preview.jpg` | theme picker, fastfetch's random art |

## Window styling

A theme can carry its window look as well as its colours (after Ryoku's rices): an optional `config/themes/<name>/style.conf` of `key=value` lines. themectl renders it to `~/.local/state/dots/theme/hypr-style.lua`, which `config/hypr/modules/41-theme-style.lua` loads after the defaults in `40-appearance.lua` and before `46-look.lua`, so `dots-look glass`, dev mode and game mode still win over it. A theme without one renders an empty file, so the last theme's styling doesn't stick.

| Key | Values |
|---|---|
| `gaps_in` `gaps_out` `gaps_workspaces` `border_size` `rounding` | whole numbers |
| `rounding_power` `active_opacity` `inactive_opacity` `dim_strength` | decimals (`2`, `0.95`) |
| `shadow` `blur` `dim_inactive` | `on` / `off` |
| `shadow_range` `shadow_power` `blur_size` `blur_passes` | whole numbers |
| `shadow_color` | `#rrggbb` or `#rrggbbaa` |

Anything else is skipped with a warning (and refused by `import`). Themes with one today: ryu, catppuccin, rose-pine, rose-pine-moon, vantablack, retro-82, ethereal, lumon. Delete the file to put a theme back on the defaults.

**Bundles.** `themectl export <name>` packs `colors.sh`, `look.conf`, `style.conf`, the wallpaper and preview into one `.tar.gz`. `themectl import` lists the archive first and refuses anything but those plain files, checks the palette and style, and writes `config/themes/<name>/` (never over an existing theme); `git add` it to keep it. `themectl save <name>` snapshots the live desktop: the current palette and `look.conf`, the wallpaper on screen, and Hyprland's live gaps, border, rounding, opacity, shadow and blur. Both need the live checkout (`dots.liveConfig`).

## Templates

Templates use `${key}` for `#rrggbb`, `${key_hex}` for the bare hex (Hyprland's `rgb()` wants that), `${key_rgb}` for `r g b` decimals, `${key_rgb_csv}` for `r, g, b` decimals (Obsidian / Vencord), and `${is_dark}` (`true`/`false`, OBS). Substitution is `envsubst` with an **explicit variable list**, so anything that isn't a palette key — `$TIME`, `$HOME`, shell variables in the target format — passes through untouched.

| Template | Rendered to | Consumed by |
|---|---|---|
| `hyprland.lua.in` | `hyprland.lua` | `pcall(dofile, …)` at the end of `config/hypr/hyprland.lua` — window borders |
| `ghostty.in` | `ghostty` | `config-file = ?…` in `config/ghostty/config` (the `?` makes it optional) |
| `nvim.lua.in` | `nvim.lua` | watched by Neovim's `config/nvim/lua/config/theme.lua`, re-applied live in every instance |
| `yazi.toml.in` | `yazi.toml` | linked as `~/.config/yazi/theme.toml` (`home/yazi.nix`) |
| `btop.theme.in` | `btop.theme` | linked as `~/.config/btop/themes/dots.theme` |
| `fzf.fish.in` | `fzf.fish` | sourced by fish at interactive start |
| `swayosd.css.in` | `swayosd.css` | linked as `~/.config/swayosd/style.css` |
| `gtk.css.in` | `gtk.css` | copied to `~/.config/gtk-3.0/` and `gtk-4.0/` |
| `kvantum.kvconfig.in` | `kvantum.kvconfig` | linked into `~/.config/Kvantum/KvGlass#/` |
| `zathura.in` | `zathura` | `include`d at the end of the zathurarc from `home/documents.nix` |
| `tmux.conf.in` | `tmux.conf` | `source-file -q` at the end of `config/tmux/tmux.conf`; re-sourced on switch |
| `cava.in` | `cava` | linked as `~/.config/cava/config` (`home/theming.nix`) |
| `zen-palette.css.in` | `zen-palette.css` | `--dots-*` custom properties, `@import`ed by `config/zen/userContent.css` for the per-site styles in `config/zen/sites/` |
| `share-picker.css.in` | `share-picker.css` | `stylesheets:` in `config/hyprland-preview-share-picker/config.yaml` |
| `vencord.css.in` | `vencord.css` | linked as `~/.local/share/discord-phoenix/sunbird/themes/dots.theme.css` for Sunbird (`home/discord.nix`); themectl touches the link so it reloads live |
| `kdeglobals.in` | `kdeglobals` | its `[Colors:*]` and `[WM]` groups replace those in `~/.config/kdeglobals` (the rest of the file is kept; the original is saved once as `kdeglobals.dots-backup`). KDE apps such as the Kdenlive Flatpak read it |
| `qtct.conf.in` | `qtct.conf` | copied to `~/.config/qt{5,6}ct/colors/dots.conf` and selected by `dots-appearance`, so every Qt 5/6 app (including Flatpaks) inherits the theme palette even outside Kvantum widgets |
| `calibre.json.in` | `calibre.json` | merged into `~/.config/calibre/gui.json` as `color_palette = "dark"` with the `dots` dark palette (skipped while Calibre is running, backed up once as `gui.json.dots-backup`) |
| `foot.ini.in` | `foot.ini` | linked as `~/.config/foot/foot.ini` (`home/theming.nix`) |
| `kiwix.qss.in` | `kiwix.qss` | appended to Kiwix Desktop's stylesheet at startup via the `kiwix` overlay in `lib/overlays.nix` |
| `obs.ovt.in` | `obs.ovt` | linked as `~/.config/obs-studio/themes/Dots.ovt`, a variant of OBS's Yami. Pick it once: Settings → Appearance → Theme Yami, Style Dots. OBS reads it at start |
| `obsidian.css.in` | `obsidian.css` | the `dots-theme` CSS snippet in `Documents/notes` (`home/obsidian/default.nix`), reloaded live on theme switch |

Not template-driven but still themed:

| Thing | How |
|---|---|
| Quickshell Rise, lock screen | read `colors.sh` directly via `~/.local/state/dots/shell/current/theme/colors.sh` |
| Login greeter (`greetd`) | baked `defaults.json` + live `greeter.json` — see [Desktop → login](desktop.md#login-greetd) |
| Websites in Zen | `config/zen/sites/<domain>.css` (from dusky), each wrapped in `@-moz-document domain(…)` and coloured from `--dots-*`; delete a file to stop theming that site |

## Adding a theme

```fish
cp -r ~/dots/config/themes/kanagawa ~/dots/config/themes/mytheme
$EDITOR ~/dots/config/themes/mytheme/colors.sh
# drop in wallpaper.jpg / preview.png if you have them
themectl set mytheme
```

No rebuild — themectl reads the working tree directly. `git add` it when you're happy.

Every key must be present. `themectl set` checks before rendering and refuses with `theme '<name>' is missing palette keys: …`, leaving the previous theme in place — copying an existing palette and editing values is the safe way to start.

A rebuild *is* needed if you make the new theme `dots.greeter.theme` or `dots.theme`, since those are baked.

## Adding a template

1. Write `config/themes/_templates/<name>.in` using `${key}` / `${key_hex}`.
2. `themectl reload` — every `*.in` is rendered automatically, no registration.
3. Point the app at `~/.local/state/dots/theme/<name>`: a `mkOutOfStoreSymlink` in a home module, an include line in the app's own config under `config/`, or a `*_compat` step in `pkgs/dots-cli/dots_cli/themectl_compat.py` if it needs copying (that last one needs a rebuild — `dots-cli` is a packaged tool).
4. If the app needs a nudge to pick up changes, add it to `reload_apps` in `pkgs/dots-cli/dots_cli/themectl_compat.py`.

If a template references a name that isn't a palette key, it passes through unsubstituted and themectl warns `unsubstituted tokens remain in …` with the first few offenders. The check matches any `${name}` left in the output, so a target format that legitimately uses `${…}` will warn too.

## Wallpapers

- Pool: `~/Pictures/wallpapers` (top level only; jpg/jpeg/png/webp).
- `dots-set-wallpaper <file>` hands the file to Rise, which draws the wallpaper with the desktop theme's transition (`ext/shaders/wallpaper_transition.frag`; without a desktop theme, Omarchy 4.5's slanted band opening from the centre). It falls back to `awww img` when Rise isn't running or a wallpaper command is set. It records the file at `~/.local/state/dots/theme/wallpaper`.
- **Theme intros** (after Omarchy 4.5): a short clip that plays once when you switch to a theme, then settles on its wallpaper with no second transition. `themectl` looks for the theme's own `intro.{mp4,webm,mkv,mov,m4v}`, then `~/.local/share/dots/intros/<theme>.<ext>`; keep clips that aren't yours to publish in the second place, out of this public repo. Intros are silent, play even under windows, and never reach the lock screen's still. Reloading the current theme or changing only the wallpaper plays none, and a clip that stalls hands over after 30 s. Rebuild the transition shader with the `qsb` line in `config/quickshell/rise/ext/README.md`.
- `dots-current-wallpaper` reads that link (falling back to `awww query`).
- **Depth wallpapers** (after Ryoku's Stage), off until switched on with `SUPER + CTRL + ALT + D` or `qs -c rise ipc call depth toggle`: the wallpaper's subject is cut out and drawn again over the desktop clock, visualiser and widgets, so they sit behind it. `dots-depth <image>` makes the cut-out with rembg's isnet-general-use model (pinned in `home/desktop-tools/default.nix`, so nothing is downloaded at run time), at idle priority, once per file, cached in `~/.cache/dots/depth/` (at most 3840 px on the long edge). A wallpaper with no clear subject (a landscape: under 2 % or over 85 % of the picture) is left flat, and so are videos. The cut-out is a Bottom-layer surface (`DepthLayer.qml`) mapped again after any widget appears, which keeps it over the widgets and under every window; it takes no input. It follows per-workspace wallpapers too. The switch is kept in `~/.local/state/dots/shell/depth`; delete `~/.cache/dots/depth` to redo the cut-outs.
- **Per-workspace wallpapers** (after Ryoku): a workspace can keep a wallpaper of its own. In the wallpaper picker, **Shift+Enter** sets the card in front for the focused workspace only (again on the same card gives the workspace back the global wallpaper); from a shell, `themectl bg workspace [<file>|clear]` (no file pins what the workspace shows now). Each screen draws its active workspace's own wallpaper, else the global one, with the usual transition on a workspace switch. Display only: the recorded wallpaper, the auto theme's colours, the lock screens and the login greeter follow the global one. Kept by workspace name in `~/.local/state/dots/workspace-wallpapers.json`; Rise draws them, so they don't apply with a wallpaper command set in the picker. IPC: `qs -c rise ipc call wallpaper assign <workspace> <path>`, `unassign <workspace>`, `assignments` (`""` means the focused workspace).
- Setting a theme with its own `wallpaper.*` overrides the current wallpaper; setting one without leaves it alone.
- To give a theme a different wallpaper without changing the repo, put it at `~/.local/share/dots/wallpapers/<theme>.{jpg,jpeg,png,webp}`. It wins over the theme's own `wallpaper.*` when switching and in the theme drawer. The login greeter's build-time copy (`dots.greeter.theme`) still uses the repo's file; the live greeter copy follows the wallpaper on screen.
