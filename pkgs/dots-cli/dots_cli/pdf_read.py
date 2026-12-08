"""Read-only inspection commands for dots-pdf."""

from __future__ import annotations

import difflib
import sys
from pathlib import Path

from .common import die, run_cmd
from .pdf_common import PdfGlobalOpts, emit_checked, need_pdf, run_annot, run_pcpu, strip_pdf


def cmd_info(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    emit_checked(["pdfinfo", "--", pdf])
    print("\n-- signatures --")
    sig = run_cmd(["pyhanko", "sign", "list", pdf], check=False)
    if sig.stdout:
        sys.stdout.write(sig.stdout)
    print("\n-- form fields --")
    form = run_cmd(["pdfcpu", "-c", "disable", "form", "list", pdf], check=False)
    for line in (form.stdout + form.stderr).splitlines()[:40]:
        print(line)
    print("\n-- attachments --")
    att = run_cmd(["pdfcpu", "-c", "disable", "attachments", "list", pdf], check=False)
    for line in (att.stdout + att.stderr).splitlines()[:20]:
        print(line)
    return 0


def cmd_text(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    target = args[1] if len(args) > 1 and args[1] else "-"
    emit_checked(["pdftotext", "-layout", "--", pdf, target])
    return 0


def cmd_grep(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no pattern given")
    res = run_cmd(["pdfgrep", "-n", "-i", "--color", "never", "--", args[1], pdf], check=False)
    if res.stdout:
        sys.stdout.write(res.stdout)
    if res.stderr:
        sys.stderr.write(res.stderr)
    return res.code


def cmd_find(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    if len(args) < 2 or not args[1]:
        die("no term given")
    sys.stdout.write(run_annot(["find", pdf, "-", args[1]]))
    return 0


def cmd_outline(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    run_pcpu(["bookmarks", "list", pdf])
    return 0


def cmd_annots(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    run_pcpu(["annotations", "list", pdf])
    return 0


def cmd_images(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    out_dir = args[1] if len(args) > 1 and args[1] else f"{strip_pdf(pdf)}.images"
    Path(out_dir).mkdir(parents=True, exist_ok=True)
    emit_checked(["pdfimages", "-all", "--", pdf, f"{out_dir}/img"])
    print(out_dir)
    return 0


def cmd_render(args: list[str], opts: PdfGlobalOpts) -> int:
    pdf = need_pdf(args[0] if args else "")
    page = args[1] if len(args) > 1 and args[1] else "1"
    dpi = args[2] if len(args) > 2 and args[2] else "110"
    out = (args[3] if len(args) > 3 and args[3] else "") or opts.out or f"{strip_pdf(pdf)}.p{page}.png"
    prefix = out.removesuffix(".png")
    emit_checked(["pdftoppm", "-r", dpi, "-f", page, "-l", page, "-png", "-singlefile", "--", pdf, prefix])
    print(out)
    return 0


def cmd_diff(args: list[str], _opts: PdfGlobalOpts) -> int:
    pdf_a = need_pdf(args[0] if args else "")
    pdf_b = need_pdf(args[1] if len(args) > 1 else "")
    a_text = run_cmd(["pdftotext", "-layout", "--", pdf_a, "-"]).stdout.splitlines(keepends=True)
    b_text = run_cmd(["pdftotext", "-layout", "--", pdf_b, "-"]).stdout.splitlines(keepends=True)
    sys.stdout.writelines(difflib.unified_diff(a_text, b_text, fromfile=pdf_a, tofile=pdf_b))
    return 0
