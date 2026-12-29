#!/usr/bin/env python3
"""Implementation of scripts/privacy-check.sh and scripts/git-hooks/pre-commit."""

from __future__ import annotations

import getpass
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

PRIVACY_SKIP_RE = re.compile(
    r"\.(?:png|jpe?g|svgz?|ttf|otf|qsb|wav|gif|lock|zip)$"
    r"|^scripts/(?:privacy-check\.sh|hook-helper\.py)$"
    r"|(?P<up>(?:^|/)\.upstream-rev$)"
)
PRIVACY_RE = re.compile(
    r"\b(?:WD ?(?:Black|Blue|Red|Green)|FireCuda|BarraCuda|IronWolf"
    r"|(?:Samsung ?)?[89][0-9]0 ?(?:EVO|PRO|Pro|Evo)|Intel ?[0-9]{3}p|SN[0-9]{3,4}X?)\b"
    r"|\b(?:RTX|GTX) ?[0-9]{3,4}\b|\bRX ?[0-9]{4}\b|\bsm_[0-9]{2,3}\b"
    r"|CUDA_ARCHITECTURES=[0-9]"
    r"|\b[0-9]+ ?Gi?B (?:card|VRAM|of VRAM|RAM|of RAM)\b"
    r"|\b(?:i[3579]-)?1[0-9]{4}(?:F|K|KF|KS|T)\b|\bRyzen [0-9] [0-9]{4}"
    r"|/dev/disk/by-id/(?:nvme|ata|scsi|usb|wwn|mmc)-[A-Za-z0-9][A-Za-z0-9_.:-]{7,}"
    r"|_[0-9A-F]{12,}-[0-9]{2}\b"
    r"|\b[0-9]{3,4}x[0-9]{3,4}@[0-9]|\b[0-9]{3}(?:\.[0-9]+)? ?Hz\b"
    r'|\bid_uuid *[=:] *"?[0-9A-Fa-f]{4}'
    r"|^[ \t]*[0-9A-Fa-f]{40}[ \t]*$"
)
FLAKE_NIX_REF_RE = re.compile(r"\./[A-Za-z0-9_./-]+\.nix")
DISPATCH_EXTS: frozenset[str] = frozenset({".conf", ".jsonc", ".sh", ".lua"})


def git_ls_files(*args: str) -> list[str]:
    out = subprocess.check_output(["git", "ls-files", "-z", *args], cwd=REPO_ROOT)
    return [p for p in out.decode("utf-8", errors="replace").split("\0") if p]


def _scan_lines(label: str, lines: list[str], *, skip_comments: bool) -> list[str]:
    hits: list[str] = []
    for idx, line in enumerate(lines, start=1):
        if (skip_comments and line.startswith("#")) or "privacy: allow" in line:
            continue
        if PRIVACY_RE.search(line):
            prefix = f"{label}:{idx}:" if label else f"{idx}:"
            hits.append(f"{prefix}{line}"[:200])
    return hits


def privacy_files() -> list[str]:
    hits: list[str] = []
    for rel in git_ls_files():
        full = REPO_ROOT / rel
        if PRIVACY_SKIP_RE.search(rel) or not full.is_file():
            continue
        raw = full.read_bytes()
        if b"\x00" in raw[:8192]:
            continue
        lines = raw.decode("utf-8", errors="replace").splitlines()
        hits.extend(_scan_lines(rel, lines, skip_comments=False))
    return hits


def privacy_message(msg_arg: str) -> int:
    msg_path = Path(msg_arg)
    if not msg_path.is_file() or not os.access(msg_path, os.R_OK):
        print(f"privacy-check: cannot read message file: {msg_arg}", file=sys.stderr)
        return 2
    lines: list[str] = []
    for ln in msg_path.read_text(encoding="utf-8", errors="replace").splitlines():
        if re.match(r"^# -* >8 -*$", ln):
            break
        lines.append(ln)
    return _report_privacy_hits(_scan_lines("", lines, skip_comments=True))


def _report_privacy_hits(hits: list[str]) -> int:
    if not hits:
        return 0
    print(
        "privacy-check: hardware details in a public repo "
        "(move them to ~/.config/dots-local, or mark the line 'privacy: allow'):"
    )
    for hit in hits:
        print(f"    {hit}")
    return 1


def run_privacy(argv: list[str]) -> int:
    mode = argv[0] if argv else "files"
    if mode == "files":
        return _report_privacy_hits(privacy_files())
    if mode == "message" and len(argv) >= 2:
        return privacy_message(argv[1])
    print("usage: privacy-check.sh files | message FILE", file=sys.stderr)
    return 2


def check_tracked_nix() -> int:
    fail = 0
    flake_text = (REPO_ROOT / "flake.nix").read_text(encoding="utf-8")
    tracked = set(git_ls_files())
    for ref in sorted(set(FLAKE_NIX_REF_RE.findall(flake_text))):
        rel = ref.removeprefix("./")
        if not (REPO_ROOT / rel).exists():
            print(f"pre-commit: flake references missing file: {rel}")
            fail = 1
        elif rel not in tracked:
            print(f"pre-commit: flake references UNTRACKED file: {rel}  (git add it)")
            fail = 1
    untracked = [
        p for p in git_ls_files("--others", "--exclude-standard", "--", "modules/") if p.endswith(".nix")
    ]
    if untracked:
        print("pre-commit: untracked module(s) would be silently skipped (git add them):")
        for item in untracked:
            print(f"    {item}")
        fail = 1
    return fail


def _secret_blob(rel: str) -> str:
    staged = subprocess.run(
        ["git", "diff", "--cached", "--name-only", "-z", "--", rel],
        cwd=REPO_ROOT,
        capture_output=True,
        check=False,
    )
    if staged.stdout.strip(b"\x00"):
        shown = subprocess.run(
            ["git", "show", f":{rel}"], cwd=REPO_ROOT, capture_output=True, text=True, check=False
        )
        return shown.stdout
    full = REPO_ROOT / rel
    return full.read_text(encoding="utf-8", errors="replace") if full.is_file() else ""


def check_sops_secrets() -> int:
    fail = 0
    for rel in git_ls_files("--", "secrets/*"):
        if not (REPO_ROOT / rel).is_file():
            continue
        blob = _secret_blob(rel)
        has_sops = any(ln.startswith("sops:") for ln in blob.splitlines())
        if not has_sops or "ENC[" not in blob:
            print(f"pre-commit: {rel} is not SOPS-encrypted — refusing to commit it")
            fail = 1
    return fail


def _file_dispatch_hits(path: Path, needle: str) -> list[str]:
    rel = path.relative_to(REPO_ROOT)
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    return [
        f"    {rel}:{idx}:{ln}"
        for idx, ln in enumerate(lines, 1)
        if needle in ln and "hl.dsp" not in ln
    ]


def check_hyprctl_dispatch() -> int:
    needle = "hyprctl" + " dispatch"
    hits: list[str] = []
    for folder in ("config", "scripts"):
        root = REPO_ROOT / folder
        files = sorted(p for p in root.rglob("*") if p.is_file() and p.suffix in DISPATCH_EXTS) if root.is_dir() else []
        for path in files:
            hits.extend(_file_dispatch_hits(path, needle))
    if hits:
        print(f"pre-commit: legacy '{needle}' string(s) — these fail silently:")
        print("\n".join(hits))
        return 1
    return 0


def run_python_checks() -> int:
    env = dict(os.environ)
    if not env.get("QMLLINT") and shutil.which("nix"):
        proc = subprocess.run(
            [
                "nix",
                "build",
                "--no-link",
                "--print-out-paths",
                "--no-warn-dirty",
                ".#nixosConfigurations.nixos.pkgs.qt6.qtdeclarative",
            ],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            env["QMLLINT"] = f"{proc.stdout.strip().splitlines()[-1]}/bin/qmllint"
    fail = 0
    for script in ("qml-check.py", "command-check.py", "docs-check.py"):
        rc = subprocess.run(["python3", "-I", f"scripts/{script}"], cwd=REPO_ROOT, env=env, check=False).returncode
        if rc != 0:
            fail = 1
    return fail


NIXOS_EVAL_APPLY = (
    "cfg: let base = cfg.extendModules { modules = [ "
    "({ lib, ... }: { system.replaceDependencies.replacements = lib.mkForce [ ]; }) ]; }; "
    "in { toplevel = base.config.system.build.toplevel.drvPath; "
    "replacements = map (r: { old = r.oldDependency.drvPath; new = r.newDependency.drvPath; }) "
    "cfg.config.system.replaceDependencies.replacements; }"
)


def _eval_target(label: str, cmd: list[str]) -> int:
    print(f"pre-commit: evaluating {label}", flush=True)
    proc = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        print(f"pre-commit: EVAL FAILED for {label}")
        print("\n".join(proc.stderr.splitlines()[-15:]))
        return 1
    return 0


def run_nix_evals() -> int:
    if shutil.which("nix") is None:
        return 0
    user = os.environ.get("DOTS_USERNAME") or getpass.getuser()
    base = [
        "nix",
        "eval",
        "--no-warn-dirty",
        "--option",
        "abort-on-warn",
        "true",
        "--option",
        "allow-import-from-derivation",
        "false",
    ]
    # system.replaceDependencies triggers IFD on toplevel.drvPath, forcing a
    # full system build at eval time (which fails in CI on requireFile pkgs).
    # Evaluate baseSystem + each replacement's drvPath directly instead.
    checks = (
        (
            "nixosConfigurations.nixos.config.system.build.toplevel",
            [*base, "--json", ".#nixosConfigurations.nixos", "--apply", NIXOS_EVAL_APPLY],
        ),
        (
            f'homeConfigurations."{user}@linux".activationPackage',
            [*base, f'.#homeConfigurations."{user}@linux".activationPackage.drvPath'],
        ),
        (
            f'homeConfigurations."{user}@linux-desktop".activationPackage',
            [*base, f'.#homeConfigurations."{user}@linux-desktop".activationPackage.drvPath'],
        ),
        (
            "nixosConfigurations.vm.config.system.build.toplevel",
            [*base, "--json", ".#nixosConfigurations.vm", "--apply", NIXOS_EVAL_APPLY],
        ),
        ("checks.x86_64-linux.vm", [*base, ".#checks.x86_64-linux.vm.drvPath"]),
    )
    return 1 if sum(_eval_target(label, cmd) for label, cmd in checks) else 0


def run_linters() -> int:
    cmds: list[list[str]] = []
    if shutil.which("statix"):
        cmds.append(["statix", "check", "."])
    if shutil.which("deadnix"):
        cmds.append(["deadnix", "--fail", "-L", "."])
    if shutil.which("nixfmt"):
        cmds.append(["bash", "scripts/audit.sh", "nixfmt"])
    cmds.append(["bash", "scripts/audit.sh", "ai"])
    fail = 0
    for cmd in cmds:
        if subprocess.run(cmd, cwd=REPO_ROOT, check=False).returncode != 0:
            fail = 1
    return fail


def run_pre_commit() -> int:
    steps = (
        check_tracked_nix(),
        check_sops_secrets(),
        run_privacy(["files"]),
        check_hyprctl_dispatch(),
        run_python_checks(),
        run_nix_evals(),
        run_linters(),
    )
    if any(rc != 0 for rc in steps):
        return 1
    print("pre-commit: ok")
    return 0


def main(argv: list[str]) -> int:
    if argv and argv[0] == "privacy":
        return run_privacy(argv[1:])
    if argv and argv[0] == "pre-commit":
        return run_pre_commit()
    print("usage: hook-helper.py {privacy|pre-commit} [args...]", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
