# Global Agent Rules

## Communication
- Keep responses concise and direct.
- Use clickable `file://` links for referenced files and line ranges.
- Ask for clarification when requirements are ambiguous rather than guessing.

## Environment & Workflow
- NixOS / Nix flakes + direnv + fish + Neovim. Prefer `nix` / project devshells over global mutable installs.
- Do not commit, push, or rewrite git history unless explicitly asked.
- Never run `sudo`, system switches (`nh os switch`, `nixos-rebuild switch`), or reboots — ask the user to run them.
- Confirm before hard-to-undo operations (deleting user data, clearing caches, killing user apps, force operations).

## Code & Security Hygiene
- Never place secrets, credentials, or personal/hardware-identifying details in tracked files, logs, or chat.
- Always manage API keys and secrets with `sops` / `sops-nix` (encrypted in `secrets/`, read from the decrypted runtime path) — never suggest or store keys in plaintext files, shell rc/universal variables, or command-line args.
- Shell scripts: strict mode, quote expansions, use arrays for argument lists, `--` before user args, `mktemp` for temp files, no `eval`.
- Python scripts: run with `python3 -I`, pass argument lists to `subprocess` (no `shell=True`), set network timeouts, write files atomically (`mkstemp` + `os.replace`).
- Validate changes before reporting (build/lint/test), and state clearly what was and wasn't tested.
