{
  config,
  lib,
  pkgs,
  dotsLink,
  ...
}:

let
  cfg = config.dots.antigravity;
in
{
  options.dots.antigravity = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Manage Antigravity CLI global customizations (~/.gemini/config) and seed settings.json defaults.";
    };

    editorMode = lib.mkOption {
      type = lib.types.enum [
        "default"
        "vim"
      ];
      default = "vim";
      description = "Input editor mode seeded into ~/.gemini/antigravity-cli/settings.json.";
    };

    vimInsertFirst = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Start new Antigravity CLI prompts in Insert mode when editorMode is vim.";
    };

    colorScheme = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9 ._-]+";
      default = "terminal";
      description = "TUI color scheme seeded into settings.json (terminal inherits the Ghostty/themectl palette).";
    };

    toolPermission = lib.mkOption {
      type = lib.types.enum [
        "request-review"
        "proceed-in-sandbox"
        "always-proceed"
        "strict"
      ];
      default = "proceed-in-sandbox";
      description = "Default tool permission policy seeded into settings.json.";
    };

    effort = lib.mkOption {
      type = lib.types.enum [
        "low"
        "medium"
        "high"
        "max"
      ];
      default = "medium";
      description = "Default reasoning effort level seeded into settings.json.";
    };

    denyPermissions = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[^[:space:]].*");
      default = [
        "command(sudo)"
        "command(doas)"
        "command(nh os switch)"
        "command(nixos-rebuild switch)"
        "command(reboot)"
        "command(poweroff)"
        "read_file(/var/lib/sops-nix/key.txt)"
        "read_file(/persist/var/lib/sops-nix/key.txt)"
        "read_file(~/.config/sops/age/keys.txt)"
      ];
      description = "Default permissions.deny list seeded into settings.json when unset.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Link individual entries inside ~/.gemini/config/ rather than the whole
    # directory so Antigravity can still write runtime state (e.g. config.json).
    home.file = {
      ".gemini/config/rules/AGENTS.md".source = dotsLink "antigravity/rules/AGENTS.md";
      ".gemini/config/hooks.json".source = dotsLink "antigravity/hooks.json";
      ".gemini/config/hooks".source = dotsLink "antigravity/hooks";
      ".gemini/config/skills/code-review".source = dotsLink "antigravity/skills/code-review";
      ".gemini/config/skills/nix-validate".source = dotsLink "antigravity/skills/nix-validate";
      ".gemini/config/skills/socratic-tutor".source = dotsLink "antigravity/skills/socratic-tutor";
    };

    # Antigravity CLI rewrites settings.json itself (sparse persistence), so seed
    # defaults only when unset instead of symlinking a read-only store file.
    home.activation.antigravitySettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ ! -v DRY_RUN ]]; then
        f="$HOME/.gemini/antigravity-cli/settings.json"
        mkdir -p "$(dirname "$f")"
        [ -s "$f" ] || echo '{}' > "$f"
        tmp=$(${pkgs.coreutils}/bin/mktemp "$(dirname "$f")/.settings.json.XXXXXX")
        if ${lib.getExe pkgs.jq} \
          --arg editorMode ${lib.escapeShellArg cfg.editorMode} \
          --argjson vimInsertFirst ${lib.boolToString cfg.vimInsertFirst} \
          --arg colorScheme ${lib.escapeShellArg cfg.colorScheme} \
          --arg toolPermission ${lib.escapeShellArg cfg.toolPermission} \
          --arg effort ${lib.escapeShellArg cfg.effort} \
          --argjson deny ${lib.escapeShellArg (builtins.toJSON cfg.denyPermissions)} \
          '
            .editorMode //= $editorMode
            # has(), not //=: //= treats false as missing and undid a false
            | (if has("vimInsertFirst") then . else .vimInsertFirst = $vimInsertFirst end)
            | .colorScheme //= $colorScheme
            | (if .toolPermission == "auto" then .toolPermission = $toolPermission else . end)
            | .toolPermission //= $toolPermission
            | .effort //= $effort
            | .permissions //= {}
            | .permissions.deny //= $deny
          ' "$f" > "$tmp"; then
          chmod 600 "$tmp"
          mv "$tmp" "$f"
        else
          rm -f "$tmp"
        fi
      fi
    '';
  };
}
