"""Page organisation, conversion, and GUI handoff commands for dots-pdf."""

from __future__ import annotations

import shutil
import tempfile
from pathlib import Path

from .common import die, spawn_detached, which
from .pdf_common import PdfGlobalOpts, dest_pdf, emit_checked, need_pdf, norm_range, run_pcpu, run_qpdf, strip_pdf


def _next_unique_path(base: str, ext: str) -> str:
    cand = f"{base}.{ext}"
    idx = 1
    while Path(cand).exists():
        idx += 1
        cand = f"{base}-{idx}.{ext}"
    return cand


def cmd_merge(args: list[str], opts: PdfGlobalOpts) -> int:
    if len(args) < 2:
        die("merge needs at least two PDFs")
    for item in args:
        need_pdf(item)
    if opts.out:
        if Path(opts.out).exists() and not opts.force:
            die(f"already exists: {opts.out} (use --force)")
        out = opts.out
    else:
        out = _next_unique_path(str(Path(args[0]).parent / "merged"), "pdf")
    run_qpdf(["--empty", "--pages", *args, "--", out])
    print(out)
    return 0


def cmd_extract(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no page range given")
    out = dest_pdf(pdf, "pages", opts)
    run_qpdf([pdf, "--pages", ".", args[1], "--", out])
    print(out)
    return 0


def cmd_delete(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no page range given")
    out = dest_pdf(pdf, "trimmed", opts)
    run_pcpu(["pages", "remove", "-p", norm_range(pdf, args[1]), pdf, out], quiet=True)
    print(out)
    return 0


def cmd_reorder(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no page order given")
    out = dest_pdf(pdf, "reordered", opts)
    run_qpdf([pdf, "--pages", ".", args[1], "--", out])
    print(out)
    return 0


def cmd_rotate(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    raw_deg = args[1] if len(args) > 1 else ""
    deg = "270" if raw_deg == "-90" else raw_deg
    if deg not in ("90", "180", "270"):
        die("rotation must be 90, 180, 270 or -90")
    page_range = args[2] if len(args) > 2 and args[2] else "1-z"
    out = dest_pdf(pdf, "rotated", opts)
    run_qpdf([pdf, f"--rotate=+{deg}:{page_range}", out])
    print(out)
    return 0


def cmd_split(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    span = args[1] if len(args) > 1 and args[1] else "1"
    out_dir = opts.out or f"{strip_pdf(pdf)}.split"
    Path(out_dir).mkdir(parents=True, exist_ok=True)
    run_pcpu(["split", pdf, out_dir, span], quiet=True)
    print(out_dir)
    return 0


def cmd_crop(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no crop description given")
    out = dest_pdf(pdf, "cropped", opts)
    unit = ["-u", "po"] if args[1].startswith("[") else ["-u", "mm"]
    page_opt = ["-p", norm_range(pdf, args[2])] if (len(args) > 2 and args[2]) else []
    run_pcpu(["crop", *unit, *page_opt, "--", args[1], pdf, out], quiet=True)
    print(out)
    return 0


def cmd_number(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    fmt = args[1] if len(args) > 1 and args[1] else "Page %p of %P"
    out = dest_pdf(pdf, "numbered", opts)
    desc = "pos:bc, off:0 22, points:9, fillc:.35 .35 .35, scale:1 abs, rot:0"
    run_pcpu(["stamp", "add", "-m", "text", "--", fmt, desc, pdf, out], quiet=True)
    print(out)
    return 0


def cmd_watermark(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no watermark text given")
    desc = args[2] if len(args) > 2 and args[2] else "rot:45, scale:.55 rel, points:90, fillc:.5 .5 .5, op:.22"
    out = dest_pdf(pdf, "watermarked", opts)
    run_pcpu(["watermark", "add", "-m", "text", "--", args[1], desc, pdf, out], quiet=True)
    print(out)
    return 0


def cmd_to_images(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    fmt = args[1] if len(args) > 1 and args[1] else "png"
    dpi = args[2] if len(args) > 2 and args[2] else "150"
    if fmt not in ("png", "jpg", "jpeg"):
        die("format: png | jpg")
    out_dir = opts.out or f"{strip_pdf(pdf)}.pages"
    Path(out_dir).mkdir(parents=True, exist_ok=True)
    flag = "-png" if fmt == "png" else "-jpeg"
    emit_checked(["pdftoppm", "-r", dpi, flag, "--", pdf, f"{out_dir}/page"])
    print(out_dir)
    return 0


def cmd_from_images(args: list[str], opts: PdfGlobalOpts) -> int:
    if not args:
        die("from-images <img>... -o OUT")
    out = opts.out or f"{Path(args[0]).with_suffix('')}.pdf"
    if Path(out).exists() and not opts.force:
        die(f"already exists: {out} (use --force)")
    emit_checked(["img2pdf", "-o", out, "--", *args])
    print(out)
    return 0


def cmd_from_office(args: list[str], opts: PdfGlobalOpts) -> int:
    if which("soffice") is None:
        die("LibreOffice (soffice) is not installed")
    src = args[0] if args else ""
    if not src or not Path(src).is_file():
        die(f"not a file: {src}")
    if opts.out:
        if Path(opts.out).exists() and not opts.force:
            die(f"already exists: {opts.out} (use --force)")
        out = opts.out
    else:
        out = _next_unique_path(str(Path(src).with_suffix("")), "pdf")
    with tempfile.TemporaryDirectory() as tmp_raw:
        emit_checked(
            [
                "soffice", f"-env:UserInstallation=file://{tmp_raw}/lo-profile",
                "--headless", "--convert-to", "pdf", "--outdir", tmp_raw, "--", src,
            ],
            quiet_out=True,
        )
        made = Path(tmp_raw) / f"{Path(src).stem}.pdf"
        if not made.is_file():
            die(f"LibreOffice produced no PDF for {src}")
        shutil.move(str(made), out)
    print(out)
    return 0


def cmd_gui(args: list[str], _opts: PdfGlobalOpts) -> int:
    what = args[0] if args else ""
    pdf = need_pdf(args[1] if len(args) > 1 else "")
    bins: dict[str, list[str]] = {
        "view": ["zathura", pdf],
        "annotate": ["xournalpp", pdf],
        "arrange": ["pdfarranger", pdf],
        "edit": ["soffice", "--draw", pdf],
    }
    cmd = bins.get(what)
    if cmd is None:
        die("gui: view | annotate | arrange | edit")
    if which(cmd[0]) is None:
        die("LibreOffice (soffice) is not installed" if cmd[0] == "soffice" else f"{cmd[0]} is not installed")
    spawn_detached(cmd)
    return 0
