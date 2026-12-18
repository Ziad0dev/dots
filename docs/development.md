# Development

## Where toolchains come from

Three layers, from most to least global:

| Layer | Where | What |
|---|---|---|
| System | `modules/dev-langs.nix` | Zig and ZLS are deferred until a compatible pair builds; nixd, lua-language-server, clang_multi / clang-tools / lldb / gdb / mold / ccache / bear / meson / ninja / valgrind / cppcheck, python313 + uv / ruff / pyright, SBCL (swank, alexandria) + rlwrap |
| User, every machine | `home/profiles/base.nix`, `home/dev.nix` | go, nodejs 22, lua + luarocks, tree-sitter, gnumake, cmake, pkg-config, sqlite, shellcheck, jujutsu; nix-index + `,`, fzf, zoxide, lazygit, gh, bat, delta, eza, hyperfine, tokei, nixfmt, devenv |
| User, desktop | `home/profiles/linux-desktop.nix`, `home/reversing.nix` | Erlang 27 / Elixir / elixir-ls (OTP-matched), gcc, reverse-engineering & binary analysis tools |
| Per project | project `flake.nix` + direnv | pinned toolchain per repo |

The global layers are for editing and one-off scripts. Anything you'd hand to someone else gets its own project `flake.nix`, and `rustup` is deliberately absent because it shadows Nix-provided Rust inside devshells.

To restore Zig and ZLS system-wide, first verify a compatible Zig/ZLS pair in a separate build. Then re-enable the Zig overlay in `lib/overlays.nix` and the matching Zig and ZLS entries in `modules/dev-langs.nix`; run the full NixOS build before switching. The root flake inputs stay pinned while these system packages are deferred.

**direnv**: `programs.direnv` with nix-direnv. Shells are cached in `.direnv/` with a GC root, and re-evaluated only when `flake.nix` or `flake.lock` change. `nix develop` on its own drops into bash; use direnv or `nix develop -c fish`. For quick local Zig projects without their own flake, `~/dots` exports `devShells.x86_64-linux.zig` (`nix develop ~/dots#zig -c fish` or `use flake ~/dots#zig` in `.envrc`).

## Editors

### Neovim

Documented in [`config/nvim/README.md`](../config/nvim/README.md). The short version:

- lazy.nvim, native `vim.lsp.config` / `vim.lsp.enable`. **No Mason** — language servers, formatters and debug adapters come from Nix (`home/nvim.nix` plus the system toolchains), and each server is enabled only if its binary is on PATH (`lua_ls`, `pyright`, `ts_ls`, `rust_analyzer`, `nixd`, `zls`, `clangd`, `ruff`, `tinymist`, `texlab`, `bashls`, `taplo`, `jsonls`, `yamlls`, `cssls`, `html`, `marksman`, `elixirls`, `hls`). In a devshell, the project's server wins. JSON/YAML get SchemaStore schemas.
- **Debugging**: nvim-dap + dap-ui. `lldb-dap` for C/C++/Rust/Zig, `debugpy-adapter` (a Nix wrapper) for Python — it picks up `$VIRTUAL_ENV` or `./.venv` — and `elixir-debug-adapter` for mix tasks. VS Code-style F5/F9/F10/F11 keys; `.vscode/launch.json` in a project is read too.
- **Formatting**: conform.nvim, format-on-save on by default (`<leader>uf` toggles, `<leader>uF` per buffer), skipped for Markdown and TeX. Falls back to the LSP formatter when a filetype has none listed.
- Trouble for the problems panel, diffview for history/merges, grug-far for project search & replace, persistence for per-directory sessions, direnv.vim so `:tcd` into a project loads its devshell, treesitter-context for sticky scroll.
- Colours follow themectl live.
- **Local FIM**: llama.vim talks to `http://127.0.0.1:8012/infill` — `systemctl start llama-fim`. It conflicts with the chat-model units, so it's one or the other on the GPU.
- **Chat**: codecompanion's chat, inline edits and commands all use the local llama-server (`http://127.0.0.1:8080`, `modules/llm.nix`); start the chat model's unit first.
- Lisp: nvlime + vim-sexp. LaTeX: vimtex, with Zathura inverse search going through the `nvim-synctex` wrapper. Typst: tinymist preview.

### Emacs

`home/emacs.nix`: emacs-pgtk running as a daemon with `emacsclient` wired up. Evil (+ collection, escape), SLY for Common Lisp, paredit, rainbow-delimiters, corfu, envrc (picks up direnv), magit. `init.el` is a live link to `config/emacs/init.el`.

### Coding agents

- **Antigravity CLI (`agy`)**: installed by `modules/agents.nix` (`programs.agents.antigravity.enable`) and configured by `home/antigravity.nix` (`dots.antigravity.*`). Global customizations in `config/antigravity/` are linked individually into `~/.gemini/config/` (keeping `~/.gemini/config/` writable for runtime state): global `rules/AGENTS.md`, a `PreToolUse` safety hook (`hooks.json` → `hooks/safety-guard.py`), and custom skills (`code-review`, `nix-validate`, `socratic-tutor`). `~/.gemini/antigravity-cli/settings.json` is seeded on activation only for unset keys (`vim` editor mode, `terminal` color scheme to follow `themectl`, `proceed-in-sandbox` tool permission, `medium` effort, and `permissions.deny` guardrails), preserving interactive `/config` changes.
- **Oh My Pi (`omp`)**: configured by `config/omp/config.yml`, `config/omp/models.yml`, and the custom extension `config/omp/extensions/harness.ts` (linked into `~/.omp/agent/` by `home/profiles/linux-desktop-pkgs.nix`). Enables `unexpectedStopDetection: smart`, `todo` reminders/nudges, `task.completionProbe`, `toolInterceptor`, `lsp` diagnostics on edit/write, `ttsr`, loop guards, and shared `~/.gemini/config/skills`. `harness.ts` adds a `tool_call` safety guard (blocking `sudo`, `nh os switch`, force-push, and SOPS key reads), tracks unverified edits across `tool_result`, and enforces a bounded `agent_end` verification gate (`/harness on|off|reset|status`).
- **Claude Code & OMP**: `claude-code` is installed in `home/profiles/base.nix`; `omp` config lives in `config/omp/`. See [Local LLMs](services.md#local-llms) for `claude-local` and `omp-local`.

## Security, maths and dictation packages

Core network/security (`nmap`, `tcpdump`, `wireshark`, `hexyl`, `jq`, …) and maths/verification (`z3`, `graphviz`, `gnuplot`, `pandoc`) tools are declared directly as typed `pkgs.*` entries in `home/profiles/base.nix`; reverse-engineering and binary analysis tools (`ghidra-bin`, `ida-free`, `rizin`, `radare2`, `gdb`, `pwntools`, `aflplusplus`, …) live in `home/reversing.nix`.

The upstream `superwhisper` flake input (`overlays.default`) + `home/superwhisper.nix` provide the Superwhisper Linux release (`services.superwhisper.enable`, `package`, `hyprlandBindingsFile`). `home/profiles/linux-desktop.nix` imports and enables it; see [Desktop](desktop.md#dictation).

## Foreign binaries

`modules/foreign.nix` covers software that wasn't built for Nix. Pick by symptom:

| Situation | Use |
|---|---|
| Prebuilt ELF (release tarball, downloaded CLI, language-server binary) | Just run it — **nix-ld** provides the dynamic loader and a broad library set (GTK, X11/Wayland, Vulkan, PipeWire, NSS, OpenSSL, …) |
| AppImage | Run it directly — binfmt hands it to `appimage-run` (extended with libdecor, PipeWire, libunwind) |
| Installer or script that expects `/usr/lib`, `/bin/bash`, FHS layout | `fhs` — drops you into a bash with an FHS root built from the same library list; `DOTS_FHS=1` is set inside so your prompt/scripts can tell |
| Something Steam-runtime shaped | `steam-run <cmd>` |
| Needs a whole other distro's userland | `distrobox` (on Podman) |
| Python wheels with native code | the `python` template's `LD_LIBRARY_PATH` covers libstdc++, zlib, OpenSSL |

## Secrets

`secretspec.toml` at the repo root declares what secrets exist; values live in `pass` (GPG) or Bitwarden, never in the repo or the store.

| Secret | Required | Used by |
|---|---|---|
| `GOOGLE_BOOKS_API_KEY` | no | calibre-web metadata |

```fish
secretspec check
secretspec get GOOGLE_BOOKS_API_KEY
```

`pass-secret-service` exposes the password store over the Secret Service API, so apps that want a keyring (libsecret) get `pass` instead of gnome-keyring.

## Containers & sandboxing

Docker is rootless (`DOCKER_HOST` points at `$XDG_RUNTIME_DIR/docker.sock`) and not started at boot. Podman is installed alongside and is what distrobox uses.

**`nixwrap` (`wrap`)**: installed on Linux via `home/profiles/base.nix` (`inputs.nixwrap`) for ad-hoc Bubblewrap + pasta sandboxing (`wrap -n <cmd>`, `wrap -d ...`) or declarative package wrapping via `inputs.nixwrap.lib.${system}.mkWrap`.
