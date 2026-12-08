#!/usr/bin/env python3
"""Strict AI lint, complexity, typing, and discriminated-union ratchet for dots."""

from __future__ import annotations

import ast
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import tokenize
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BASELINE = REPO_ROOT / "scripts" / "ai-lint-baseline.json"

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type RuleId = Literal[
    "py-escape", "py-mutable-dataclass", "py-file-loc", "py-ruff", "py-pyright",
    "qml-untyped-var", "qml-unbound", "qml-escape", "qml-bool-soup", "qml-func-branches",
    "qml-file-loc", "sh-over-budget", "sh-branches", "nix-tryeval", "nix-untyped-opt",
    "nix-branches", "nix-file-loc", "lua-func-branches", "lua-file-loc",
]
ALL_RULES: tuple[RuleId, ...] = (
    "py-escape", "py-mutable-dataclass", "py-file-loc", "py-ruff", "py-pyright",
    "qml-untyped-var", "qml-unbound", "qml-escape", "qml-bool-soup", "qml-func-branches",
    "qml-file-loc", "sh-over-budget", "sh-branches", "nix-tryeval", "nix-untyped-opt",
    "nix-branches", "nix-file-loc", "lua-func-branches", "lua-file-loc",
)
type BaselineMap = dict[str, dict[RuleId, int]]


@dataclass(frozen=True, slots=True)
class StrictMode:
    kind: Literal["strict"] = "strict"

@dataclass(frozen=True, slots=True)
class RatchetMode:
    kind: Literal["ratchet"] = "ratchet"
    baseline: Path = DEFAULT_BASELINE

@dataclass(frozen=True, slots=True)
class BaselineWriteMode:
    kind: Literal["init", "shrink"]
    baseline: Path = DEFAULT_BASELINE


type LintMode = StrictMode | RatchetMode | BaselineWriteMode


@dataclass(frozen=True, slots=True)
class Violation:
    file: str
    rule: RuleId
    count: int


@dataclass(frozen=True, slots=True)
class RepoFiles:
    python: tuple[str, ...]
    qml: tuple[str, ...]
    shell: tuple[str, ...]
    nix: tuple[str, ...]
    lua: tuple[str, ...]
SHEBANG_RE = re.compile(r"^#!\s*(?:/usr/bin/env\s+)?(?:/\S*/)?(?:bash|sh|dash|ksh)(?:\s|$)")
SHELL_DATA_RE = re.compile(r"^config/themes/[^/]+/colors\.sh$")
PY_ESCAPE_RE = re.compile(r"^#\s*(?:type:\s*ignore|pyright:\s*ignore|noqa)\b")
QML_PROP_VAR_RE = re.compile(r"\bproperty\s+var\b")
QML_BOOL_STATE_RE = re.compile(r"\bproperty\s+bool\s+\w*(?:Visible|Open|Active|Expanded|Loaded|Loading|Error)\b")
QML_FUNC_RE = re.compile(r"\bfunction\s+\w+\s*\([^)]*\)\s*\{")
QML_BRANCH_RE = re.compile(r"\b(?:if|case)\b|\?")
SH_BRANCH_RE = re.compile(r"(?:^|[;&|]\s*)(?:if|elif)\b|^\s*[^#\n)]+\)\s*(?:[^#\n]|$)", re.M)
NIX_TRYEVAL_RE = re.compile(r"\btryEval\b")
NIX_UNTYPED_OPT_RE = re.compile(r"\btypes\.(?:anything|unspecified|attrs)\b")
NIX_IF_RE = re.compile(r"\bif\b")
LUA_FUNC_RE = re.compile(r"\bfunction\b")
LUA_BRANCH_RE = re.compile(r"\b(?:if|elseif)\b")
EXT_KIND: dict[str, Literal["py", "qml", "nix", "lua"]] = {".py": "py", ".qml": "qml", ".nix": "nix", ".lua": "lua"}


def parse_json(raw: str) -> JsonValue:
    val: JsonValue = json.loads(raw)
    return val


def parse_mode(argv: list[str]) -> LintMode:
    flag = argv[0] if argv else "--ratchet"
    modes: dict[str, LintMode] = {
        "--strict": StrictMode(),
        "--ratchet": RatchetMode(),
        "--init-baseline": BaselineWriteMode("init"),
        "--shrink-baseline": BaselineWriteMode("shrink"),
    }
    if flag not in modes or len(argv) > 1:
        raise SystemExit("usage: ai-lint.py [--strict|--ratchet|--init-baseline|--shrink-baseline]")
    return modes[flag]


def classify_file(rel: str) -> Literal["py", "qml", "sh", "nix", "lua", "other"]:
    full = REPO_ROOT / rel
    if not full.is_file():
        return "other"
    if full.suffix in EXT_KIND:
        return EXT_KIND[full.suffix]
    if SHELL_DATA_RE.match(rel):
        return "other"
    with full.open("rb") as fh:
        first = fh.readline(256).decode("utf-8", errors="ignore")
    return "sh" if (rel.endswith(".sh") or bool(SHEBANG_RE.match(first))) else "other"


def discover_files() -> RepoFiles:
    out = subprocess.check_output(["git", "ls-files"], cwd=REPO_ROOT, text=True)
    b: dict[str, list[str]] = {"py": [], "qml": [], "sh": [], "nix": [], "lua": []}
    for rel in out.splitlines():
        if (kind := classify_file(rel)) != "other":
            b[kind].append(rel)
    return RepoFiles(tuple(b["py"]), tuple(b["qml"]), tuple(b["sh"]), tuple(b["nix"]), tuple(b["lua"]))


def _is_unfrozen_dc(dec: ast.expr) -> bool:
    if isinstance(dec, ast.Name):
        return dec.id == "dataclass"
    if not isinstance(dec, ast.Call):
        return False
    fn = dec.func
    is_dc = (isinstance(fn, ast.Name) and fn.id == "dataclass") or (
        isinstance(fn, ast.Attribute) and fn.attr == "dataclass"
    )
    frozen = any(kw.arg == "frozen" and isinstance(kw.value, ast.Constant) and kw.value.value is True for kw in dec.keywords)
    return is_dc and not frozen


def check_python_file(rel: str) -> list[Violation]:
    text = (REPO_ROOT / rel).read_text(encoding="utf-8", errors="replace")
    try:
        toks = list(tokenize.generate_tokens(io.StringIO(text).readline))
        escapes = sum(1 for t in toks if t.type == tokenize.COMMENT and bool(PY_ESCAPE_RE.match(t.string)))
        tree = ast.parse(text, filename=rel)
        any_cnt = sum(1 for n in ast.walk(tree) if isinstance(n, ast.Name) and n.id == "Any")
        unfrozen = sum(1 for n in ast.walk(tree) if isinstance(n, ast.ClassDef) and any(_is_unfrozen_dc(d) for d in n.decorator_list))
    except (tokenize.TokenError, SyntaxError):
        escapes, any_cnt, unfrozen = (1, 0, 0)
    pairs: tuple[tuple[RuleId, int], ...] = (
        ("py-escape", escapes + any_cnt), ("py-mutable-dataclass", unfrozen),
        ("py-file-loc", max(0, len(text.splitlines()) - 350)),
    )
    return [Violation(rel, r, c) for r, c in pairs if c > 0]


def _rel_path(raw: str) -> str:
    p = Path(raw)
    resolved = p.resolve() if p.is_absolute() else (REPO_ROOT / p).resolve()
    return str(resolved.relative_to(REPO_ROOT.resolve()))


def run_ruff(py_files: tuple[str, ...]) -> list[Violation]:
    if not py_files:
        return []
    proc = subprocess.run(["ruff", "check", "--output-format=json", "--", *py_files], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    loaded = parse_json(proc.stdout or "[]")
    items = loaded if isinstance(loaded, list) else []
    counts = Counter(_rel_path(it["filename"]) for it in items if isinstance(it, dict) and isinstance(it.get("filename"), str) and isinstance(it["filename"], str))
    return [Violation(rel, "py-ruff", cnt) for rel, cnt in sorted(counts.items())]


def run_pyright(py_files: tuple[str, ...]) -> list[Violation]:
    if not py_files:
        return []
    targets = [f"./{p}" for p in py_files]
    proc = subprocess.run(["pyright", "--outputjson", *targets], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    root = parse_json(proc.stdout or "{}")
    diags = root.get("generalDiagnostics") if isinstance(root, dict) else None
    if not isinstance(diags, list):
        return []
    counts: Counter[str] = Counter()
    for d in diags:
        if isinstance(d, dict) and d.get("severity") == "error" and isinstance((f := d.get("file")), str):
            counts[_rel_path(f)] += 1
    return [Violation(rel, "py-pyright", cnt) for rel, cnt in sorted(counts.items())]


def _brace_body(text: str, start: int) -> str:
    depth, idx = 1, start
    while idx < len(text) and depth > 0:
        depth += 1 if text[idx] == "{" else (-1 if text[idx] == "}" else 0)
        idx += 1
    return text[start:idx]


def check_qml_file(rel: str) -> list[Violation]:
    text = (REPO_ROOT / rel).read_text(encoding="utf-8", errors="replace")
    clean = re.sub(r"//[^\n]*|/\*[\s\S]*?\*/", "", text)
    over = sum(1 for m in QML_FUNC_RE.finditer(clean) if len(QML_BRANCH_RE.findall(_brace_body(clean, m.end()))) > 6)
    pairs: tuple[tuple[RuleId, int], ...] = (
        ("qml-untyped-var", len(QML_PROP_VAR_RE.findall(clean))),
        ("qml-unbound", 0 if "ComponentBehavior: Bound" in clean else 1),
        ("qml-escape", text.count("qml-check: ignore")),
        ("qml-bool-soup", 1 if len(QML_BOOL_STATE_RE.findall(clean)) >= 5 else 0),
        ("qml-func-branches", over), ("qml-file-loc", max(0, len(text.splitlines()) - 350)),
    )
    return [Violation(rel, r, c) for r, c in pairs if c > 0]


def check_shell_file(rel: str) -> list[Violation]:
    lines = (REPO_ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
    code = "\n".join(ln for ln in lines if ln.strip() and not ln.lstrip().startswith("#"))
    pairs: tuple[tuple[RuleId, int], ...] = (
        ("sh-over-budget", max(0, len(lines) - 80)),
        ("sh-branches", max(0, len(SH_BRANCH_RE.findall(code)) - 6)),
    )
    return [Violation(rel, r, c) for r, c in pairs if c > 0]


def check_nix_file(rel: str) -> list[Violation]:
    lines = (REPO_ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
    clean = "\n".join(ln for ln in lines if not ln.lstrip().startswith("#"))
    pairs: tuple[tuple[RuleId, int], ...] = (
        ("nix-tryeval", len(NIX_TRYEVAL_RE.findall(clean))),
        ("nix-untyped-opt", len(NIX_UNTYPED_OPT_RE.findall(clean))),
        ("nix-branches", max(0, len(NIX_IF_RE.findall(clean)) - 6)),
        ("nix-file-loc", max(0, len(lines) - 300)),
    )
    return [Violation(rel, r, c) for r, c in pairs if c > 0]


def check_lua_file(rel: str) -> list[Violation]:
    lines = (REPO_ROOT / rel).read_text(encoding="utf-8", errors="replace").splitlines()
    clean = "\n".join(ln for ln in lines if not ln.lstrip().startswith("--"))
    over = sum(1 for ch in LUA_FUNC_RE.split(clean)[1:] if len(LUA_BRANCH_RE.findall(ch)) > 6)
    pairs: tuple[tuple[RuleId, int], ...] = (("lua-func-branches", over), ("lua-file-loc", max(0, len(lines) - 250)))
    return [Violation(rel, r, c) for r, c in pairs if c > 0]


def collect_violations(files: RepoFiles) -> list[Violation]:
    out = [v for rel in files.python for v in check_python_file(rel)]
    out.extend(run_ruff(files.python))
    out.extend(run_pyright(files.python))
    out.extend(v for rel in files.qml for v in check_qml_file(rel))
    out.extend(v for rel in files.shell for v in check_shell_file(rel))
    out.extend(v for rel in files.nix for v in check_nix_file(rel))
    out.extend(v for rel in files.lua for v in check_lua_file(rel))
    return out


def to_baseline_map(violations: list[Violation]) -> BaselineMap:
    table: BaselineMap = {}
    for v in violations:
        row = table.setdefault(v.file, {})
        row[v.rule] = row.get(v.rule, 0) + v.count
    return {k: {rk: table[k][rk] for rk in ALL_RULES if rk in table[k]} for k in sorted(table)}


def _parse_baseline(raw: str) -> BaselineMap:
    loaded = parse_json(raw)
    if not isinstance(loaded, dict):
        raise ValueError("baseline root must be a JSON object")
    out: BaselineMap = {}
    for fk, rv in loaded.items():
        if isinstance(rv, dict):
            row: dict[RuleId, int] = {r: cnt for r in ALL_RULES if isinstance((cnt := rv.get(r)), int) and not isinstance(cnt, bool)}
            if row:
                out[fk] = row
    return out


def write_atomic_json(path: Path, data: BaselineMap) -> None:
    payload = json.dumps(data, indent=2, sort_keys=True) + "\n"
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=".ai-lint-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(payload)
        os.replace(tmp_name, path)
    except BaseException:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def diff_regressions(current: BaselineMap, ceiling: BaselineMap, label: str) -> list[str]:
    return [
        f"{label}: {fk} [{rule}] {ceiling.get(fk, {}).get(rule, 0)} -> {cnt}"
        for fk, rules in sorted(current.items())
        for rule, cnt in sorted(rules.items())
        if cnt > ceiling.get(fk, {}).get(rule, 0)
    ]


def print_summary(violations: list[Violation]) -> None:
    by_rule = Counter[RuleId]()
    for v in violations:
        by_rule[v.rule] += v.count
    print(f"ai-lint: {len({v.file for v in violations})} file(s) with debt across {len(by_rule)} rule(s):")
    for rule, total in by_rule.most_common():
        print(f"  {rule:22s} {total:6d}")


def run_ratchet(current: BaselineMap, violations: list[Violation], path: Path) -> int:
    if not path.is_file():
        print(f"ai-lint: missing baseline {path}; run --init-baseline", file=sys.stderr)
        return 1
    ceiling = _parse_baseline(path.read_text(encoding="utf-8"))
    rel = str(path.resolve().relative_to(REPO_ROOT.resolve()))
    head = subprocess.run(["git", "show", f"HEAD:{rel}"], cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    errors = diff_regressions(current, ceiling, "regression")
    if head.returncode == 0:
        errors.extend(diff_regressions(ceiling, _parse_baseline(head.stdout), "baseline-tamper"))
    print_summary(violations)
    for err in errors[:40]:
        print(f"FAIL: {err}", file=sys.stderr)
    if not errors:
        print("ai-lint: ratchet ok (0 new violations)")
    return 1 if errors else 0


def run_write_baseline(mode: BaselineWriteMode, current: BaselineMap, violations: list[Violation]) -> int:
    if mode.kind == "shrink":
        ceiling = _parse_baseline(mode.baseline.read_text(encoding="utf-8")) if mode.baseline.is_file() else {}
        if errs := diff_regressions(current, ceiling, "cannot-shrink"):
            print("\n".join(errs[:20]), file=sys.stderr)
            return 1
    write_atomic_json(mode.baseline, current)
    print_summary(violations)
    return 0


def main(argv: list[str]) -> int:
    mode = parse_mode(argv)
    violations = collect_violations(discover_files())
    current = to_baseline_map(violations)
    match mode:
        case StrictMode():
            print_summary(violations)
            return 1 if violations else 0
        case RatchetMode(baseline=path):
            return run_ratchet(current, violations, path)
        case BaselineWriteMode():
            return run_write_baseline(mode, current, violations)
        case _ as unreachable:
            assert_never(unreachable)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
