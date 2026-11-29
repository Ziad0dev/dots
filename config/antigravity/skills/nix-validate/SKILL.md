---
name: nix-validate
description: >-
  Validate NixOS and home-manager flake changes: track new files, build with
  abort-on-warn, run pre-commit hooks, security audits, and format/lint checks.
---

# Nix Flake Validation

Run through these checks before declaring a NixOS / home-manager change ready:

1. **Track new files** (flakes ignore untracked files):
   ```bash
   git add -N <new-files>
   ```
2. **Build touched outputs with warnings as errors**:
   ```bash
   nix build --no-link .#nixosConfigurations.nixos.config.system.build.toplevel --option abort-on-warn true
   ```
   For home-only changes, build the matching `homeConfigurations` activation package.
3. **Run repository hooks and audits** (when present):
   ```bash
   bash scripts/git-hooks/pre-commit
   bash scripts/audit.sh <stage>   # secrets, workflows, shell, lua, nixfmt, policy, vulns
   ```
4. **Lint & format touched files**:
   - Nix: `nixfmt`
   - Shell: `shellcheck`
   - Python: `ruff check --select F,E9,B`
   - JS: `node --check`
5. **Handover**:
   - Report exact commands run and results.
   - Never run `nh os switch` or `sudo` — ask the user to switch when ready.
