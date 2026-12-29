#!/usr/bin/env python3
"""Stage runner for scripts/audit.sh."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None

SHELL_EXCLUDE_RE = re.compile(r"^config/themes/[^/]+/colors\.sh$")
SHEBANG_RE = re.compile(r"^#!\s*(?:/usr/bin/env\s+)?(?:/\S*/)?(?:bash|sh|dash|ksh)(?:\s|$)")
HOST_RE = re.compile(r"^[A-Za-z0-9_-]+$")
TEX_VER_RE = re.compile(r"-(?:tex|texdoc)$")
OUT_SUFFIX_RE = re.compile(r"-(?:fish-completions|man|doc|dev|env|info|bin)$")

STAGE_NEEDS: dict[str, tuple[str, ...]] = {
    "secrets": ("gitleaks",),
    "workflows": ("actionlint", "zizmor"),
    "shell": ("shellcheck",),
    "lua": ("luajit",),
    "nixfmt": ("nixfmt",),
    "ai": ("ruff", "pyright"),
    "ai_strict": ("ruff", "pyright"),
    "policy": (),
    "vulns": ("vulnix",),
}
ALL_STAGES: tuple[str, ...] = ("secrets", "workflows", "shell", "lua", "nixfmt", "ai", "policy")
USAGE = """\
audit.sh — repository security, lint, formatting, and policy checks.

  scripts/audit.sh [all|secrets|workflows|shell|lua|nixfmt|ai|ai-strict|policy|vulns]
"""


@dataclass(frozen=True, slots=True)
class VulnRow:
    pname: str
    version: str
    score: float
    cves: int


def parse_json(raw: str) -> JsonValue:
    val: JsonValue = json.loads(raw)
    return val


def heading(title: str) -> None:
    print(f"\n\033[1m== {title}\033[0m", flush=True)


def run_cmd(cmd: list[str]) -> int:
    return subprocess.run(cmd, cwd=REPO_ROOT, check=False).returncode


def git_files(*patterns: str) -> list[str]:
    out = subprocess.check_output(["git", "ls-files", "-z", "--", *patterns], cwd=REPO_ROOT)
    return [p for p in out.decode("utf-8", errors="replace").split("\0") if p]


def stage_secrets() -> int:
    heading("secrets: gitleaks over all history")
    return run_cmd(["gitleaks", "detect", "--no-banner", "--redact", "--log-opts=--all"])


def stage_workflows() -> int:
    heading("workflows: actionlint")
    rc1 = run_cmd(["actionlint"])
    heading("workflows: zizmor (medium and above)")
    rc2 = run_cmd(["zizmor", "--no-progress", "--min-severity", "medium", ".github/workflows"])
    return 0 if (rc1 == 0 and rc2 == 0) else 1


def _classify_shell(rel: str) -> str:
    full = REPO_ROOT / rel
    if rel.endswith(".nix") or SHELL_EXCLUDE_RE.match(rel) or not full.is_file():
        return "skip"
    with full.open("rb") as fh:
        first = fh.readline(256).decode("utf-8", errors="ignore")
    if SHEBANG_RE.match(first):
        return "shebang"
    return "bare" if (rel.startswith("scripts/") and rel.endswith(".sh")) else "skip"


def stage_shell() -> int:
    heading("shell: shellcheck")
    buckets: dict[str, list[str]] = {"shebang": [], "bare": [], "skip": []}
    for rel in git_files():
        buckets[_classify_shell(rel)].append(rel)
    shebang, bare = buckets["shebang"], buckets["bare"]
    print(
        f"checking {len(shebang) + len(bare)} script(s)"
        f" ({len(shebang)} with shebang, {len(bare)} bash-wrapped)"
    )
    rc1 = run_cmd(["shellcheck", "--severity=warning", "--", *shebang]) if shebang else 0
    rc2 = run_cmd(["shellcheck", "--shell=bash", "--severity=warning", "--", *bare]) if bare else 0
    return 0 if (rc1 == 0 and rc2 == 0) else 1


def stage_lua() -> int:
    heading("lua: syntax")
    bad = 0
    for rel in git_files("*.lua"):
        if (REPO_ROOT / rel).is_file():
            proc = subprocess.run(
                ["luajit", "-bl", rel], cwd=REPO_ROOT, stdout=subprocess.DEVNULL, check=False
            )
            if proc.returncode != 0:
                print(f"syntax error: {rel}", file=sys.stderr)
                bad = 1
    return bad


def stage_nixfmt() -> int:
    heading("nixfmt: formatting")
    files = [f for f in git_files("*.nix") if (REPO_ROOT / f).is_file()]
    return run_cmd(["nixfmt", "--check", "--", *files]) if files else 0


def stage_ai() -> int:
    heading("ai: strict complexity, typing, and union check")
    return run_cmd(["python3", "-I", "scripts/ai-lint.py", "--strict"])


def stage_ai_strict() -> int:
    heading("ai-strict: zero-tolerance full repo check")
    return run_cmd(["python3", "-I", "scripts/ai-lint.py", "--strict"])


def _report_policy(payload: JsonValue) -> int:
    if not isinstance(payload, dict):
        return 1
    stats = payload.get("stats")
    if isinstance(stats, dict):
        for k, v in stats.items():
            print(f"  {k}: {v}")
    failures = payload.get("failures")
    if isinstance(failures, list) and failures:
        for item in failures:
            print(f"FAIL: {item}", file=sys.stderr)
        return 1
    print("policy ok")
    return 0


def stage_policy() -> int:
    host = os.environ.get("DOTS_HOST", "nixos")
    heading(f"policy: {host} (security + performance guards)")
    if not HOST_RE.match(host):
        print(f"bad DOTS_HOST: {host}", file=sys.stderr)
        return 1
    expr = (
        "let f = builtins.getFlake (toString ./.); "
        f'in import ./tests/policy.nix {{ cfg = f.nixosConfigurations."{host}".config; }}'
    )
    proc = subprocess.run(
        ["nix", "eval", "--impure", "--json", "--expr", expr],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0 or not proc.stdout.strip():
        sys.stderr.write(proc.stderr)
        print("policy: nix eval failed, so nothing was checked", file=sys.stderr)
        return 1
    return _report_policy(parse_json(proc.stdout))


def _max_cvss(scores: JsonValue) -> float:
    if not isinstance(scores, dict):
        return 0.0
    vals = [float(v) for v in scores.values() if isinstance(v, int | float) and not isinstance(v, bool)]
    return max(vals, default=0.0)


def _extract_vuln_row(entry: JsonValue) -> VulnRow | None:
    if not isinstance(entry, dict):
        return None
    pname = entry.get("pname")
    version = entry.get("version")
    if not isinstance(pname, str) or not isinstance(version, str) or TEX_VER_RE.search(version):
        return None
    top = _max_cvss(entry.get("cvssv3_basescore"))
    if top < 7.0:
        return None
    affected = entry.get("affected_by")
    cves = len(affected) if isinstance(affected, list) else 0
    return VulnRow(pname=pname, version=OUT_SUFFIX_RE.sub("", version), score=top, cves=cves)


def _resolve_flake_drv(host: str) -> str | None:
    if not HOST_RE.match(host):
        print(f"bad DOTS_HOST: {host}", file=sys.stderr)
        return None
    attr = f".#nixosConfigurations.{host}"
    # Strip system.replaceDependencies.replacements to avoid IFD forcing a full
    # system build at eval time (which fails in CI on requireFile packages).
    apply_expr = (
        "cfg: (cfg.extendModules { modules = [ "
        "({ lib, ... }: { system.replaceDependencies.replacements = lib.mkForce [ ]; }) "
        "]; }).config.system.build.toplevel.drvPath"
    )
    cmd = [
        "nix", "eval", "--raw", "--option", "allow-import-from-derivation", "false",
        attr, "--apply", apply_expr,
    ]
    proc = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    drv = proc.stdout.strip()
    if proc.returncode != 0 or not drv:
        sys.stderr.write(proc.stderr)
        print(f"vulns: nix eval failed for {attr}", file=sys.stderr)
        return None
    return drv


def _resolve_vulns_cmd() -> tuple[str, list[str]] | None:
    default_target = "system" if Path("/run/current-system").exists() else "flake"
    target = os.environ.get("DOTS_VULNS_TARGET") or default_target
    if target == "system":
        return ("/run/current-system", ["vulnix", "--closure", "--json", "/run/current-system"])
    if target != "flake":
        print(f"bad DOTS_VULNS_TARGET: {target} (expected 'system' or 'flake')", file=sys.stderr)
        return None
    host = os.environ.get("DOTS_HOST", "nixos")
    drv = _resolve_flake_drv(host)
    return (f"flake:{host} (.drv)", ["vulnix", "--json", drv]) if drv else None


def _parse_vuln_items(proc: subprocess.CompletedProcess[str]) -> list[JsonValue] | None:
    raw_out = proc.stdout.strip()
    if not raw_out and proc.returncode != 0:
        sys.stderr.write(proc.stderr)
        print("vulns: vulnix returned no data (advisory; continuing)", file=sys.stderr)
        return None
    try:
        loaded = parse_json(raw_out or "[]")
    except json.JSONDecodeError:
        sys.stderr.write(proc.stderr)
        print("vulns: vulnix returned invalid JSON (advisory; continuing)", file=sys.stderr)
        return None
    return loaded if isinstance(loaded, list) else []


def stage_vulns() -> int:
    resolved = _resolve_vulns_cmd()
    if resolved is None:
        return 1
    label, cmd = resolved
    heading(f"vulns: CVEs in {label} (advisory)")
    proc = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    items = _parse_vuln_items(proc)
    if items is None:
        return 0
    print("CVSS>=7, deduplicated. Verify before panicking (nixpkgs backports fixes).\n")
    best: dict[str, VulnRow] = {}
    for raw in items:
        row = _extract_vuln_row(raw)
        if row is not None and (row.pname not in best or row.score > best[row.pname].score):
            best[row.pname] = row
    for row in sorted(best.values(), key=lambda r: -r.score):
        print(f"{row.score:<5.1f}  {row.pname} {row.version:<24s}  {row.cves} CVE(s)")
    return 0


STAGE_FNS: dict[str, Callable[[], int]] = {
    "secrets": stage_secrets,
    "workflows": stage_workflows,
    "shell": stage_shell,
    "lua": stage_lua,
    "nixfmt": stage_nixfmt,
    "ai": stage_ai,
    "ai_strict": stage_ai_strict,
    "policy": stage_policy,
    "vulns": stage_vulns,
}


def parse_stages(args: list[str]) -> tuple[list[str], int]:
    raw = args if args else ["all"]
    stages: list[str] = []
    for item in raw:
        if item in ("-h", "--help", "help"):
            return ([], 0)
        if item == "all":
            stages.extend(ALL_STAGES)
        elif item == "ai-strict":
            stages.append("ai_strict")
        elif item in STAGE_FNS:
            stages.append(item)
        else:
            print(f"audit: unknown stage: {item}", file=sys.stderr)
            return ([], 2)
    return (stages, -1)


def print_missing_tools(args: list[str]) -> int:
    stages, early = parse_stages(args)
    if early >= 0:
        return 0
    seen: list[str] = []
    for stage in stages:
        for tool in STAGE_NEEDS[stage]:
            if shutil.which(tool) is None and tool not in seen:
                seen.append(tool)
    if seen:
        print(" ".join(seen))
    return 0


def run_stages(stages: list[str]) -> int:
    failed = [s for s in stages if STAGE_FNS[s]() != 0]
    print()
    if failed:
        print(f"\033[31maudit: FAILED: {' '.join(failed)}\033[0m")
        return 1
    print(f"\033[32maudit: ok ({' '.join(stages)})\033[0m")
    return 0


def main(argv: list[str]) -> int:
    if argv and argv[0] == "--missing-tools":
        return print_missing_tools(argv[1:])
    stages, early = parse_stages(argv)
    if early >= 0:
        stream = sys.stdout if early == 0 else sys.stderr
        print(USAGE, end="", file=stream)
        return early
    return run_stages(stages)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
