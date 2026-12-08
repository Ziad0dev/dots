"""PDF workbench CLI entrypoint (ports scripts/dots-pdf.sh)."""

from __future__ import annotations

import sys
from collections.abc import Callable

from .common import CliError, die
from .pdf_common import PdfGlobalOpts
from .pdf_markup import (
    cmd_attach,
    cmd_bookmarks,
    cmd_compress,
    cmd_decrypt,
    cmd_encrypt,
    cmd_flatten,
    cmd_form,
    cmd_image,
    cmd_mark,
    cmd_meta,
    cmd_note,
    cmd_ocr,
    cmd_optimize,
    cmd_redact,
    cmd_text_add,
)
from .pdf_org import (
    cmd_crop,
    cmd_delete,
    cmd_extract,
    cmd_from_images,
    cmd_from_office,
    cmd_gui,
    cmd_merge,
    cmd_number,
    cmd_reorder,
    cmd_rotate,
    cmd_split,
    cmd_to_images,
    cmd_watermark,
)
from .pdf_read import (
    cmd_annots,
    cmd_diff,
    cmd_find,
    cmd_grep,
    cmd_images,
    cmd_info,
    cmd_outline,
    cmd_render,
    cmd_text,
)

type PdfHandler = Callable[[list[str], PdfGlobalOpts], int]

USAGE = """\
usage: dots-pdf <command> [-o OUT] [--force] [--] ...
  READ:     info | text | grep | find | outline | annots | images | render | diff
  ORGANISE: merge | extract | delete | reorder | rotate | split | crop | number | watermark
  MARK UP:  highlight | underline | strike | squiggly | note | text-add | fill | image | redact
  FORMS:    form list|export|fill|flatten | flatten
  DOCUMENT: compress | optimize | ocr | encrypt | decrypt | meta | bookmarks | attach
  CONVERT:  to-images | from-images | from-office
  GUI:      gui view|annotate|arrange|edit"""

DISPATCH: dict[str, PdfHandler] = {
    "info": cmd_info,
    "text": cmd_text,
    "grep": cmd_grep,
    "find": cmd_find,
    "outline": cmd_outline,
    "annots": cmd_annots,
    "images": cmd_images,
    "render": cmd_render,
    "diff": cmd_diff,
    "merge": cmd_merge,
    "extract": cmd_extract,
    "delete": cmd_delete,
    "reorder": cmd_reorder,
    "rotate": cmd_rotate,
    "split": cmd_split,
    "crop": cmd_crop,
    "number": cmd_number,
    "watermark": cmd_watermark,
    "highlight": lambda a, o: cmd_mark("Highlight", a, o),
    "underline": lambda a, o: cmd_mark("Underline", a, o),
    "strike": lambda a, o: cmd_mark("StrikeOut", a, o),
    "squiggly": lambda a, o: cmd_mark("Squiggly", a, o),
    "note": cmd_note,
    "text-add": cmd_text_add,
    "fill": cmd_text_add,
    "image": cmd_image,
    "redact": cmd_redact,
    "form": cmd_form,
    "flatten": cmd_flatten,
    "compress": cmd_compress,
    "optimize": cmd_optimize,
    "ocr": cmd_ocr,
    "encrypt": cmd_encrypt,
    "decrypt": cmd_decrypt,
    "meta": cmd_meta,
    "bookmarks": cmd_bookmarks,
    "attach": cmd_attach,
    "to-images": cmd_to_images,
    "from-images": cmd_from_images,
    "from-office": cmd_from_office,
    "gui": cmd_gui,
}


def _parse_global_opts(argv: list[str]) -> tuple[list[str], PdfGlobalOpts]:
    out = ""
    force = False
    pos: list[str] = []
    idx = 0
    while idx < len(argv):
        tok = argv[idx]
        if tok in ("-o", "--out"):
            if idx + 1 >= len(argv) or not argv[idx + 1]:
                die(f"{tok} needs a path")
            out = argv[idx + 1]
            idx += 2
        elif tok == "--force":
            force = True
            idx += 1
        elif tok == "--":
            pos.extend(argv[idx + 1 :])
            break
        else:
            pos.append(tok)
            idx += 1
    return pos, PdfGlobalOpts(out=out, force=force)


def run_pdf(argv: list[str]) -> int:
    """Entrypoint for dots-pdf."""
    try:
        args, opts = _parse_global_opts(argv)
        cmd = args[0] if args else ""
        if cmd in ("", "-h", "--help", "help"):
            print(USAGE)
            return 0
        handler = DISPATCH.get(cmd)
        if handler is None:
            die(f"unknown command: {cmd} (try: dots-pdf help)")
        return handler(args[1:], opts)
    except CliError as err:
        if err.message:
            print(f"dots-pdf: {err.message}", file=sys.stderr)
        return err.code
