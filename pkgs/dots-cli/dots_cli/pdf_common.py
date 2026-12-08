"""Shared typed helpers for dots-pdf and dots-pdfsign."""

from __future__ import annotations

import getpass
import os
import re
import sys
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import NoReturn

from .common import CliError, CmdResult, die, dots_dir, run_cmd


@dataclass(frozen=True, slots=True)
class PdfGlobalOpts:
    out: str = ""
    force: bool = False


def annot_js_path() -> Path:
    if env_js := os.environ.get("DOTS_PDF_JS"):
        return Path(env_js)
    bundled = Path(__file__).resolve().parents[3] / "scripts" / "dots-pdf-annot.js"
    if bundled.is_file():
        return bundled
    return dots_dir() / "scripts" / "dots-pdf-annot.js"


def need_pdf(path: str) -> str:
    if not path:
        die("no PDF given")
    if not Path(path).is_file():
        die(f"not a file: {path}")
    return path


def strip_pdf(path: str) -> str:
    return path[:-4] if path.endswith(".pdf") else path


def unique_suffixed_pdf(pdf: str, suffix: str) -> str:
    base = strip_pdf(pdf)
    pattern = re.compile(rf"^(.*)\.{re.escape(suffix)}(?:-\d+)?$")
    if match := pattern.match(base):
        base = match.group(1)
    out = f"{base}.{suffix}.pdf"
    idx = 1
    while Path(out).exists():
        idx += 1
        out = f"{base}.{suffix}-{idx}.pdf"
    return out


def dest_pdf(pdf: str, suffix: str, opts: PdfGlobalOpts) -> str:
    if opts.out:
        if Path(opts.out).exists() and not opts.force:
            die(f"already exists: {opts.out} (use --force)")
        out = opts.out
    else:
        out = unique_suffixed_pdf(pdf, suffix)
    if Path(out).resolve(strict=False) == Path(pdf).resolve(strict=True):
        die("refusing to overwrite the original")
    return out


def forward_fail(res: CmdResult) -> NoReturn:
    msg = res.stderr if res.stderr else res.stdout
    if msg:
        sys.stderr.write(msg if msg.endswith("\n") else f"{msg}\n")
    raise CliError("", code=res.code or 1)


def emit_checked(cmd: Sequence[str], *, to_stderr: bool = False, quiet_out: bool = False) -> None:
    res = run_cmd(cmd, check=False)
    if res.code != 0:
        forward_fail(res)
    if not quiet_out and res.stdout:
        target = sys.stderr if to_stderr else sys.stdout
        target.write(res.stdout)
    if res.stderr:
        sys.stderr.write(res.stderr)


def page_count(pdf: str) -> int:
    res = run_cmd(["pdfinfo", "--", pdf], check=False)
    if res.code != 0:
        forward_fail(res)
    found: int | None = None
    for line in res.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[0] == "Pages:":
            found = int(parts[1])
            break
    if found is None:
        raise CliError(f"cannot read page count of {pdf}")
    return found


def page_size(pdf: str, page: str) -> tuple[float, float]:
    res = run_cmd(["pdfinfo", "-f", page, "-l", page, "--", pdf], check=False)
    if res.code != 0:
        forward_fail(res)
    dims: tuple[float, float] | None = None
    for line in res.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 6 and parts[0] == "Page" and parts[1] == page and parts[2] == "size:":
            dims = (float(parts[3]), float(parts[5]))
            break
    if dims is None:
        raise CliError(f"cannot read page size of page {page}")
    return dims


def norm_range(pdf: str, spec: str) -> str:
    return spec.replace("z", str(page_count(pdf)))


def read_secret(env_var: str, prompt: str, *, allow_empty_env: bool = True) -> str:
    if env_var in os.environ:
        val = os.environ[env_var]
        if allow_empty_env or val:
            return val
    if not sys.stdin.isatty():
        raise CliError(f"need a password: set {env_var} or run from a terminal")
    return getpass.getpass(prompt)


def run_qpdf(args: Sequence[str]) -> None:
    res = run_cmd(["qpdf", *args], check=False)
    if res.stderr:
        sys.stderr.write(res.stderr)
    if res.code == 3:
        print("dots-pdf: qpdf finished with warnings", file=sys.stderr)
        return
    if res.code != 0:
        if not res.stderr and res.stdout:
            sys.stderr.write(res.stdout)
        raise CliError("", code=res.code or 1)


def run_pcpu(args: Sequence[str], *, quiet: bool = False) -> None:
    res = run_cmd(["pdfcpu", "-c", "disable", *args], check=False)
    if res.code != 0:
        combined = f"{res.stdout}{res.stderr}".strip()
        if combined:
            print(combined, file=sys.stderr)
        raise CliError("", code=1)
    if not quiet:
        if res.stdout:
            sys.stdout.write(res.stdout)
        if res.stderr:
            sys.stderr.write(res.stderr)


def run_annot(args: Sequence[str]) -> str:
    res = run_cmd(["mutool", "run", str(annot_js_path()), *args], check=False)
    if res.code != 0:
        forward_fail(res)
    return res.stdout


def run_annot_out(args: Sequence[str], out_path: str, *, echo_stderr: bool = False) -> None:
    res = run_cmd(["mutool", "run", str(annot_js_path()), *args], check=False)
    if res.code != 0:
        Path(out_path).unlink(missing_ok=True)
        forward_fail(res)
    if echo_stderr and res.stdout:
        sys.stderr.write(res.stdout)
    if res.stderr:
        sys.stderr.write(res.stderr)


def last_hit(pdf: str, term: str) -> tuple[str, str, str, str, str]:
    lines = [ln.strip() for ln in run_annot(["find", pdf, "-", term]).splitlines() if ln.strip()]
    if not lines:
        die(f"text not found: {term}")
    parts = lines[-1].split()
    if len(parts) < 5:
        die(f"unexpected find output for: {term}")
    return (parts[0], parts[1], parts[2], parts[3], parts[4])


def human_size(path: str) -> str:
    res = run_cmd(["du", "-h", "--", path], check=False)
    if res.code == 0 and res.stdout:
        return res.stdout.split("\t", 1)[0].strip()
    size = float(Path(path).stat().st_size)
    for unit in ("B", "K", "M", "G"):
        if size < 1024.0 or unit == "G":
            return f"{size:.1f}{unit}" if unit != "B" else f"{int(size)}B"
        size /= 1024.0
    return f"{size:.1f}G"
