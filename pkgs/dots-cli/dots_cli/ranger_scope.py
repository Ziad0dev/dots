"""Ranger file preview dispatcher (port of config/ranger/scope.sh)."""

from __future__ import annotations

import os
import subprocess
import sys
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import run_cmd, which

EXIT_OK = 0
EXIT_FAIL = 1
EXIT_PLAIN = 2
EXIT_FIX_WIDTH = 3
EXIT_FIX_HEIGHT = 4
EXIT_FIXED = 5
EXIT_IMG_CACHE = 6
EXIT_IMG_DIRECT = 7

HIGHLIGHT_SIZE_MAX = 262143
HIGHLIGHT_TABWIDTH = 8
HIGHLIGHT_STYLE = "pablo"
PYGMENTIZE_STYLE = "autumn"

USAGE = (
    "usage: ranger-scope <FILE_PATH> <PV_WIDTH> <PV_HEIGHT> "
    "<IMAGE_CACHE_PATH> <PV_IMAGE_ENABLED>"
)

ARCHIVE_EXTS: frozenset[str] = frozenset(
    {
        "a", "ace", "alz", "arc", "arj", "bz", "bz2", "cab", "cpio", "deb",
        "gz", "jar", "lha", "lz", "lzh", "lzma", "lzo", "rpm", "rz", "t7z",
        "tar", "tbz", "tbz2", "tgz", "tlz", "txz", "tz", "tzo", "war",
        "xpi", "xz", "z", "zip",
    }
)
ODF_EXTS: frozenset[str] = frozenset({"odt", "ods", "odp", "sxw"})
HTML_EXTS: frozenset[str] = frozenset({"htm", "html", "xhtml"})


@dataclass(frozen=True, slots=True)
class ScopeReq:
    file_path: str
    safe_path: str
    pv_width: str
    pv_height: str
    image_cache_path: str
    image_enabled: bool
    ext: str


@dataclass(frozen=True, slots=True)
class ChainExt:
    kind: Literal["chain"] = "chain"
    commands: tuple[tuple[str, ...], ...] = ()
    fail_code: int | None = EXIT_FAIL


@dataclass(frozen=True, slots=True)
class PdfExt:
    kind: Literal["pdf"] = "pdf"


@dataclass(frozen=True, slots=True)
class NoExt:
    kind: Literal["none"] = "none"


type ExtPreview = ChainExt | PdfExt | NoExt


@dataclass(frozen=True, slots=True)
class TextMime:
    kind: Literal["text"] = "text"


@dataclass(frozen=True, slots=True)
class ChainMime:
    kind: Literal["chain"] = "chain"
    commands: tuple[tuple[str, ...], ...] = ()


@dataclass(frozen=True, slots=True)
class FallbackMime:
    kind: Literal["fallback"] = "fallback"


type MimePreview = TextMime | ChainMime | FallbackMime


def _run_direct(cmd: Sequence[str]) -> bool:
    if not cmd or which(cmd[0]) is None:
        return False
    sys.stdout.flush()
    proc = subprocess.run(list(cmd), check=False)
    return proc.returncode == 0


def _run_piped(first: Sequence[str], second: Sequence[str]) -> bool:
    if not first or not second or which(first[0]) is None or which(second[0]) is None:
        return False
    sys.stdout.flush()
    p1 = subprocess.run(list(first), stdout=subprocess.PIPE, check=False)
    if p1.returncode != 0:
        return False
    p2 = subprocess.run(list(second), input=p1.stdout, check=False)
    return p2.returncode == 0


def _capture_line(cmd: Sequence[str]) -> str:
    if not cmd or which(cmd[0]) is None:
        return ""
    res = run_cmd(cmd, check=False)
    return res.stdout.strip() if res.code == 0 else ""


def _parse_req(argv: Sequence[str]) -> ScopeReq:
    file_path = argv[0]
    safe_path = f"./{file_path}" if file_path.startswith("-") else file_path
    base = Path(file_path).name
    ext = base.rsplit(".", 1)[1].lower() if "." in base else ""
    return ScopeReq(
        file_path=file_path,
        safe_path=safe_path,
        pv_width=argv[1],
        pv_height=argv[2],
        image_cache_path=argv[3],
        image_enabled=(argv[4] == "True"),
        ext=ext,
    )


def _handle_image_preview(req: ScopeReq) -> int:
    orientation = _capture_line(
        ["identify", "-format", "%[EXIF:Orientation]\n", "--", req.file_path]
    )
    if orientation and orientation != "1":
        converted = _run_direct(
            ["convert", "--", req.file_path, "-auto-orient", req.image_cache_path]
        )
        if converted:
            return EXIT_IMG_CACHE
    return EXIT_IMG_DIRECT


def _classify_ext(req: ScopeReq) -> ExtPreview:
    fp, sp = req.file_path, req.safe_path
    if req.ext in ARCHIVE_EXTS:
        return ChainExt(
            commands=(("atool", "--list", "--", fp), ("bsdtar", "--list", "--file", fp))
        )
    if req.ext in ODF_EXTS:
        return ChainExt(commands=(("odt2txt", "--", sp),))
    if req.ext in HTML_EXTS:
        return ChainExt(
            commands=(
                ("w3m", "-dump", "--", sp),
                ("lynx", "-dump", "--", fp),
                ("elinks", "-dump", sp),
            ),
            fail_code=None,
        )
    exact: dict[str, ExtPreview] = {
        "rar": ChainExt(commands=(("unrar", "lt", "-p-", "--", fp),)),
        "7z": ChainExt(commands=(("7z", "l", "-p", "--", fp),)),
        "torrent": ChainExt(commands=(("transmission-show", "--", fp),)),
        "pdf": PdfExt(),
    }
    return exact.get(req.ext, NoExt())


def _run_pdf_preview(req: ScopeReq) -> int:
    fmt_cmd = ["fmt", "-w", req.pv_width]
    if _run_piped(["pdftotext", "-l", "10", "-nopgbrk", "-q", "--", req.file_path, "-"], fmt_cmd):
        return EXIT_FIXED
    if _run_piped(["mutool", "draw", "-F", "txt", "-i", "--", req.file_path, "1-10"], fmt_cmd):
        return EXIT_FIXED
    if _run_direct(["exiftool", "--", req.safe_path]):
        return EXIT_FIXED
    return EXIT_FAIL


def _dispatch_ext(req: ScopeReq, action: ExtPreview) -> int | None:
    match action:
        case ChainExt(commands=cmds, fail_code=fail_code):
            return EXIT_FIXED if any(_run_direct(c) for c in cmds) else fail_code
        case PdfExt():
            return _run_pdf_preview(req)
        case NoExt():
            return None
        case _ as unreachable:
            assert_never(unreachable)


def _tput_colors() -> int:
    raw = _capture_line(["tput", "colors"])
    try:
        return int(raw)
    except ValueError:
        return 0


def _run_text_mime(req: ScopeReq) -> int:
    try:
        size = os.stat(req.file_path).st_size
    except OSError:
        return EXIT_PLAIN
    if size > HIGHLIGHT_SIZE_MAX:
        return EXIT_PLAIN
    out_fmt = "xterm256" if _tput_colors() >= 256 else "ansi"
    cmd = [
        "highlight",
        f"--replace-tabs={HIGHLIGHT_TABWIDTH}",
        f"--out-format={out_fmt}",
        f"--style={HIGHLIGHT_STYLE}",
        "--force",
        "--",
        req.file_path,
    ]
    return EXIT_FIXED if _run_direct(cmd) else EXIT_PLAIN


def _classify_mime(req: ScopeReq, mimetype: str) -> MimePreview:
    if mimetype.startswith("text/") or mimetype.endswith("/xml"):
        return TextMime()
    if mimetype.startswith("image/"):
        return ChainMime(commands=(("exiftool", "--", req.safe_path),))
    if mimetype.startswith(("video/", "audio/")):
        return ChainMime(
            commands=(("mediainfo", "--", req.safe_path), ("exiftool", "--", req.safe_path))
        )
    return FallbackMime()


def _dispatch_mime(req: ScopeReq, action: MimePreview) -> int:
    match action:
        case TextMime():
            return _run_text_mime(req)
        case ChainMime(commands=cmds):
            return EXIT_FIXED if any(_run_direct(c) for c in cmds) else EXIT_FAIL
        case FallbackMime():
            print("----- File Type Classification -----", flush=True)
            ok = _run_direct(["file", "--dereference", "--brief", "--", req.file_path])
            return EXIT_FIXED if ok else EXIT_FAIL
        case _ as unreachable:
            assert_never(unreachable)


def _preview_file(req: ScopeReq) -> int:
    mimetype = _capture_line(["file", "--dereference", "--brief", "--mime-type", "--", req.file_path])
    if req.image_enabled and mimetype.startswith("image/"):
        return _handle_image_preview(req)
    ext_rc = _dispatch_ext(req, _classify_ext(req))
    return ext_rc if ext_rc is not None else _dispatch_mime(req, _classify_mime(req, mimetype))


def run_ranger_scope(argv: list[str]) -> int:
    """Entrypoint matching Ranger's 5-arg scope.sh contract and exit codes."""
    if argv and argv[0] in ("-h", "--help"):
        print(USAGE)
        return EXIT_OK
    if len(argv) < 5:
        print(f"ranger-scope: expected 5 arguments\n{USAGE}", file=sys.stderr)
        return EXIT_FAIL
    return _preview_file(_parse_req(argv))
