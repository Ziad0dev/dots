"""Markup, forms, document processing, and metadata commands for dots-pdf."""

from __future__ import annotations

import base64
import os
import shutil
import sys
import tempfile
from pathlib import Path

from .common import CliError, atomic_write_text, die, run_cmd
from .pdf_common import (
    PdfGlobalOpts,
    dest_pdf,
    emit_checked,
    human_size,
    last_hit,
    need_pdf,
    read_secret,
    run_annot_out,
    run_pcpu,
    run_qpdf,
    strip_pdf,
)

META_KEYS: frozenset[str] = frozenset({"Title", "Author", "Subject", "Keywords", "Creator", "Producer"})
ENCRYPT_FLAGS: dict[str, tuple[str, ...]] = {
    "--no-print": ("--print=none",),
    "--no-copy": ("--extract=n",),
    "--no-modify": ("--modify=none", "--annotate=n"),
}


def cmd_mark(kind: str, args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no search term given")
    color = args[2] if len(args) > 2 else ""
    pages = args[3] if len(args) > 3 and args[3] else "all"
    out = dest_pdf(pdf, "marked", opts)
    run_annot_out(["mark", pdf, out, kind, args[1], color, pages], out, echo_stderr=True)
    print(out)
    return 0


def cmd_note(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 5:
        die("usage: note <pdf> <page> <x> <y> <text>")
    out = dest_pdf(pdf, "noted", opts)
    run_annot_out(["note", pdf, out, args[1], args[2], args[3], " ".join(args[4:])], out)
    print(out)
    return 0


def cmd_text_add(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    rest = args[1:]
    if rest and rest[0] == "--after":
        if len(rest) < 4:
            die("usage: text-add <pdf> --after <anchor> <size> <text>")
        page, _, hy1, hx2, _ = last_hit(pdf, rest[1])
        size = rest[2]
        x, y = f"{float(hx2) + 6:g}", f"{float(hy1) - 0.4 * float(size) - 1:g}"
        text = " ".join(rest[3:])
    else:
        if len(rest) < 5:
            die("usage: text-add <pdf> <page> <x> <y> <size> <text>")
        page, x, y, size, text = rest[0], rest[1], rest[2], rest[3], " ".join(rest[4:])
    if not text:
        die("no text given")
    out = dest_pdf(pdf, "filled", opts)
    run_annot_out(["freetext", pdf, out, page, x, y, size, text], out)
    print(out)
    return 0


def cmd_image(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    img = args[1] if len(args) > 1 else ""
    if not img or not Path(img).is_file():
        die(f"image not found: {img or '<none>'}")
    rest = args[2:]
    if rest and rest[0] == "--after":
        page, _, hy1, hx2, _ = last_hit(pdf, rest[1] if len(rest) > 1 else "")
        width = rest[2] if len(rest) > 2 and rest[2] else "140"
        x, y = f"{float(hx2) + 6:g}", f"{float(hy1) - 4:g}"
    else:
        if len(rest) < 4:
            die("usage: image <pdf> <png> <page> <x> <y> <width>")
        page, x, y, width = rest[0], rest[1], rest[2], rest[3]
    out = dest_pdf(pdf, "stamped", opts)
    run_annot_out(["stamp", pdf, out, page, x, y, width, img], out)
    print(out)
    return 0


def cmd_redact(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    mode = args[1] if len(args) > 1 else ""
    arg = args[2] if len(args) > 2 else ""
    if not arg:
        die("usage: redact <pdf> --text TERM | --box PAGE:x1,y1,x2,y2")
    out = dest_pdf(pdf, "redacted", opts)
    if mode == "--text":
        run_annot_out(["redact-text", pdf, out, arg], out, echo_stderr=True)
    elif mode == "--box":
        page, _, box = arg.partition(":")
        run_annot_out(["redact-box", pdf, out, page, box], out, echo_stderr=True)
    else:
        die("redact needs --text or --box")
    print(out)
    return 0


def cmd_flatten(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    out = dest_pdf(pdf, "flat", opts)
    run_qpdf(["--generate-appearances", "--flatten-annotations=all", pdf, out])
    print(out)
    return 0


def cmd_form(args: list[str], opts: PdfGlobalOpts) -> int:
    sub = args[0] if args else ""
    pdf = need_pdf(args[1] if len(args) > 1 else "")
    if sub == "list":
        run_pcpu(["form", "list", pdf])
        return 0
    if sub == "export":
        out = opts.out or f"{strip_pdf(pdf)}.form.json"
        run_pcpu(["form", "export", pdf, out], quiet=True)
        print(out)
        return 0
    if sub == "fill":
        data = args[2] if len(args) > 2 else ""
        if not data or not Path(data).is_file():
            die("usage: form fill <pdf> <data.json>")
        out = dest_pdf(pdf, "filled", opts)
        run_pcpu(["form", "fill", pdf, data, out], quiet=True)
        print(out)
        return 0
    if sub == "flatten":
        return cmd_flatten([pdf], opts)
    raise CliError("form: list | export | fill | flatten", 1)


def cmd_compress(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    level = args[1] if len(args) > 1 and args[1] else "ebook"
    if level not in ("screen", "ebook", "printer", "prepress"):
        die("level: screen | ebook | printer | prepress")
    out = dest_pdf(pdf, "small", opts)
    emit_checked([
        "gs", "-q", "-dNOPAUSE", "-dBATCH", "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.6",
        f"-dPDFSETTINGS=/{level}", f"-sOutputFile={out}", pdf,
    ])
    print(f"{human_size(pdf)} \u2192 {human_size(out)}", file=sys.stderr)
    print(out)
    return 0


def cmd_optimize(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    out = dest_pdf(pdf, "optimized", opts)
    run_qpdf(["--linearize", "--object-streams=generate", "--recompress-flate", pdf, out])
    print(f"{human_size(pdf)} \u2192 {human_size(out)}", file=sys.stderr)
    print(out)
    return 0


def cmd_ocr(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    out = dest_pdf(pdf, "ocr", opts)
    lang = os.environ.get("DOTS_PDF_OCR_LANG") or "eng"
    emit_checked(["ocrmypdf", "--skip-text", "--rotate-pages", "--deskew", "-l", lang, pdf, out], to_stderr=True)
    print(out)
    return 0


def cmd_encrypt(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    qopts: list[str] = []
    for flag in args[1:]:
        if flag not in ENCRYPT_FLAGS:
            die(f"unknown option: {flag}")
        qopts.extend(ENCRYPT_FLAGS[flag])
    upw = read_secret("DOTS_PDF_PASS", "open password (empty = none): ")
    opw = os.environ.get("DOTS_PDF_OWNER_PASS") or base64.b64encode(os.urandom(18)).decode("ascii")
    if "\n" in upw or "\n" in opw:
        die("passwords cannot contain newlines")
    out = dest_pdf(pdf, "locked", opts)
    with tempfile.TemporaryDirectory() as tmp_raw:
        arg_file = Path(tmp_raw) / "args"
        atomic_write_text(arg_file, "\n".join(["--encrypt", upw, opw, "256", *qopts, "--"]) + "\n", mode=0o600)
        run_qpdf([pdf, f"@{arg_file}", out])
    print(out)
    return 0


def cmd_decrypt(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    out = dest_pdf(pdf, "unlocked", opts)
    pw = read_secret("DOTS_PDF_PASS", "password: ")
    with tempfile.TemporaryDirectory() as tmp_raw:
        pw_file = Path(tmp_raw) / "pw"
        atomic_write_text(pw_file, pw, mode=0o600)
        run_qpdf([f"--password-file={pw_file}", "--decrypt", pdf, out])
    print(out)
    return 0


def _parse_meta_flags(rest: list[str]) -> list[str]:
    if rest[0] == "--strip":
        return ["-all:all="]
    flags: list[str] = []
    for kv in rest:
        if "=" not in kv:
            die(f"expected Key=Value, got: {kv}")
        k, _, v = kv.partition("=")
        if k not in META_KEYS:
            die("metadata key must be Title, Author, Subject, Keywords, Creator or Producer")
        flags.append(f"-{k}={v}")
    return flags


def cmd_meta(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    rest = args[1:]
    if not rest:
        res = run_cmd(["exiftool", "-G1", "-a", "-s", "--", pdf], check=False)
        for line in res.stdout.splitlines():
            if "PDF" in line or "XMP" in line:
                print(line)
        return 0
    flags = _parse_meta_flags(rest)
    out = dest_pdf(pdf, "meta", opts)
    with tempfile.TemporaryDirectory() as tmp_raw:
        work = Path(tmp_raw) / "work.pdf"
        clean = Path(tmp_raw) / "clean.pdf"
        shutil.copyfile(pdf, work)
        emit_checked(["exiftool", "-q", "-overwrite_original", *flags, "--", str(work)])
        run_qpdf(["--linearize", str(work), str(clean)])
        shutil.move(str(clean), out)
    print(out)
    return 0


def cmd_bookmarks(args: list[str], opts: PdfGlobalOpts) -> int:
    sub = args[0] if args else ""
    pdf = need_pdf(args[1] if len(args) > 1 else "")
    if sub == "export":
        out = opts.out or f"{strip_pdf(pdf)}.bookmarks.json"
        run_pcpu(["bookmarks", "export", pdf, out], quiet=True)
    elif sub == "import":
        bm = args[2] if len(args) > 2 else ""
        if not bm or not Path(bm).is_file():
            die("usage: bookmarks import <pdf> <bookmarks.json>")
        out = dest_pdf(pdf, "bookmarked", opts)
        run_pcpu(["bookmarks", "import", pdf, bm, out], quiet=True)
    elif sub == "clear":
        out = dest_pdf(pdf, "nobookmarks", opts)
        run_pcpu(["bookmarks", "remove", pdf, out], quiet=True)
    else:
        die("bookmarks: export | import | clear")
    print(out)
    return 0


def cmd_attach(args: list[str], opts: PdfGlobalOpts) -> int:
    sub = args[0] if args else ""
    pdf = need_pdf(args[1] if len(args) > 1 else "")
    rest = args[2:]
    if sub == "list":
        run_pcpu(["attachments", "list", pdf])
        return 0
    if sub == "add":
        if not rest:
            die("attach add <pdf> <files...>")
        out = dest_pdf(pdf, "attached", opts)
        shutil.copyfile(pdf, out)
        try:
            run_pcpu(["attachments", "add", "--force", out, *rest], quiet=True)
        except BaseException:
            Path(out).unlink(missing_ok=True)
            raise
        print(out)
        return 0
    if sub == "extract":
        out_dir = rest[0] if rest and rest[0] else f"{strip_pdf(pdf)}.attachments"
        Path(out_dir).mkdir(parents=True, exist_ok=True)
        run_pcpu(["attachments", "extract", pdf, out_dir], quiet=True)
        print(out_dir)
        return 0
    raise CliError("attach: add | list | extract", 1)
