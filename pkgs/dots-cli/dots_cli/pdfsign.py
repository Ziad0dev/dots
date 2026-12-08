"""Cryptographic PDF signing CLI (port of scripts/dots-pdfsign.sh)."""

from __future__ import annotations

import getpass
import os
import sys
import tempfile
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CliError, atomic_write_text, die, run_cmd
from .pdf_common import emit_checked, need_pdf, unique_suffixed_pdf
from .pdfsign_ops import (
    AnchorPlace,
    BoxOrPresetPlace,
    FieldOrAutoPlace,
    Placement,
    SignMeta,
    SignPaths,
    SignReq,
    exec_cert,
    exec_image,
    exec_import,
    exec_init,
    exec_status,
    resolve_placement,
    sign_paths,
)

USAGE = """usage: dots-pdfsign <command>

  init [CN] [email]      create a local self-signed signing certificate (once)
  import <p12> [--store-pass]
                         use a real certificate (.p12/.pfx) instead; the
                         passphrase is only saved with --store-pass
  image <png|jpg|->      set the handwritten-signature image shown in visible
                         signatures (white is made transparent); `-` removes it
  status                 show the active certificate and signature image
  cert                   print the path of the public certificate to hand out
  fields <pdf>           list signature fields (and who has signed)
  sign [opts] <pdf>      sign; writes <pdf>.signed.pdf, then .signed-2.pdf, ...
                         (never the original)
  verify <pdf>           validate every signature in the file

sign options
  --field NAME           fill an existing (empty) signature field
  --page N               page for a visible signature (default: last)
  --box x1,y1,x2,y2      visible box in PDF points, origin bottom-left
  --where PRESET         bottom-right | bottom-left | bottom-center |
                         top-right | top-left | top-center
  --at TEXT              visible box placed right after the last occurrence of
                         TEXT, e.g. --at "Signature:"
  --image PNG            appearance image for this signature only
  --no-image             text-only appearance even if an image is configured
  --reason TEXT          reason (default: "Signed")
  --location TEXT        location
  --contact TEXT         contact info
  --name TEXT            signer name override
  --certify              certification signature (no further changes allowed)
  --pades                PAdES baseline signature
  --timestamp-url URL    RFC 3161 timestamp authority (network access)
  --out PATH             output path

Without --field/--page/--box/--where/--at the signature is invisible, or fills
the first empty signature field if the document already has one.

Cert:   $XDG_DATA_HOME/dots/pdfsign/signing.p12
Pass:   $XDG_CONFIG_HOME/dots/pdfsign.pass   (or env DOTS_PDFSIGN_PASS)
Note:   a self-signed certificate proves integrity, not identity: recipients
        see "unknown signer" until they trust `dots-pdfsign cert`."""

VALUE_OPTS: frozenset[str] = frozenset(
    {
        "--field", "--page", "--box", "--where", "--at", "--image",
        "--out", "--reason", "--location", "--contact", "--name", "--timestamp-url",
    }
)
FLAG_OPTS: frozenset[str] = frozenset({"--no-image", "--certify", "--pades"})
type AdminKind = Literal["init", "import", "image", "status", "cert"]
type TargetKind = Literal["fields", "verify"]


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class AdminCmd:
    kind: AdminKind
    args: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class PdfTargetCmd:
    kind: TargetKind
    pdf: str = ""


@dataclass(frozen=True, slots=True)
class SignDocCmd:
    kind: Literal["sign"] = "sign"
    args: tuple[str, ...] = ()


type PdfSignCmd = HelpCmd | AdminCmd | PdfTargetCmd | SignDocCmd


def _write_style(cfg_path: Path, image: str) -> None:
    lines = [
        "stamp-styles:\n  dots:\n    type: text\n    border-width: 1",
        "    text-box-style:\n      font-size: 7\n    stamp-text: |-",
        "      Digitally signed by %(signer)s\n      %(ts)s",
    ]
    if image:
        if any(ch in image for ch in ('"', "\\", "\n")):
            die(f"image path may not contain quotes, backslashes or newlines: {image}")
        lines.append(
            f'    background: "{image}"\n    background-opacity: 1\n'
            "    background-layout:\n      x-align: mid\n      y-align: top\n"
            "      margins: {left: 6, right: 6, top: 4, bottom: 22}\n"
            "    inner-content-layout:\n      x-align: left\n      y-align: bottom\n"
            "      margins: {left: 4, right: 4, top: 2, bottom: 3}"
        )
    cfg_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def _resolve_passfile(paths: SignPaths, tmp_dir: Path) -> Path:
    tmp_pass = tmp_dir / "pass"
    if env_pw := os.environ.get("DOTS_PDFSIGN_PASS"):
        atomic_write_text(tmp_pass, env_pw, mode=0o600)
        return tmp_pass
    if paths.pass_file.is_file():
        return paths.pass_file
    if not sys.stdin.isatty():
        raise CliError("no passphrase: set DOTS_PDFSIGN_PASS or run from a terminal")
    atomic_write_text(tmp_pass, getpass.getpass("certificate passphrase: "), mode=0o600)
    return tmp_pass


def _build_pyhanko_args(cfg_path: Path, req: SignReq, fieldspec: str, *, visible: bool) -> list[str]:
    args = ["--config", str(cfg_path), "sign", "addsig", "--field", fieldspec, "--reason", req.meta.reason]
    for flag, val in (
        ("--location", req.meta.location),
        ("--contact-info", req.meta.contact),
        ("--name", req.meta.name),
        ("--timestamp-url", req.meta.tsa_url),
    ):
        if val:
            args.extend([flag, val])
    for enabled, flag in ((req.certify, "--certify"), (req.pades, "--use-pades"), (visible, "--style-name")):
        if enabled:
            args.append(flag)
    if visible:
        args.append("dots")
    return args


def _choose_placement(vals: dict[str, str]) -> Placement:
    if vals["--field"]:
        return FieldOrAutoPlace(field=vals["--field"])
    if vals["--at"] and not vals["--box"]:
        return AnchorPlace(text=vals["--at"])
    if vals["--box"] or vals["--where"] or vals["--page"]:
        return BoxOrPresetPlace(page=vals["--page"], box=vals["--box"], where=vals["--where"])
    return FieldOrAutoPlace()


def _consume_sign_tok(
    args: tuple[str, ...], idx: int, vals: dict[str, str], bools: set[str]
) -> int | None:
    tok = args[idx]
    if tok in VALUE_OPTS:
        if idx + 1 >= len(args):
            raise CliError(f"{tok} requires a value")
        vals[tok] = args[idx + 1]
        return idx + 2
    if tok in FLAG_OPTS:
        bools.add(tok)
        return idx + 1
    if tok == "--" or not tok.startswith("-"):
        return None
    raise CliError(f"unknown option: {tok}")


def _scan_sign_flags(args: tuple[str, ...], default_img: str) -> tuple[dict[str, str], set[str], str]:
    vals: dict[str, str] = {k: "" for k in VALUE_OPTS}
    vals["--reason"] = "Signed"
    vals["--image"] = default_img
    bools: set[str] = set()
    idx = 0
    while idx < len(args):
        nxt = _consume_sign_tok(args, idx, vals, bools)
        if nxt is None:
            idx += 1 if args[idx] == "--" else 0
            break
        idx = nxt
        if "--no-image" in bools:
            vals["--image"] = ""
            bools.discard("--no-image")
    return (vals, bools, args[idx] if idx < len(args) else "")


def _parse_sign_req(paths: SignPaths, args: tuple[str, ...]) -> SignReq:
    default_img = str(paths.sig_img) if paths.sig_img.is_file() else ""
    vals, bools, raw_pdf = _scan_sign_flags(args, default_img)
    pdf = need_pdf(raw_pdf)
    if not paths.cert.is_file():
        die("no certificate yet — run: dots-pdfsign init (or import)")
    image = vals["--image"]
    if image and not Path(image).is_file():
        die(f"image not found: {image}")
    out = vals["--out"] or unique_suffixed_pdf(pdf, "signed")
    if out == pdf or Path(out).resolve(strict=False) == Path(pdf).resolve(strict=True):
        die("refusing to overwrite the original")
    if Path(out).exists():
        die(f"already exists: {out}")
    meta = SignMeta(vals["--reason"], vals["--location"], vals["--contact"], vals["--name"], vals["--timestamp-url"])
    return SignReq(pdf, out, image, "--certify" in bools, "--pades" in bools, _choose_placement(vals), meta)


def _exec_sign(paths: SignPaths, args: tuple[str, ...]) -> int:
    req = _parse_sign_req(paths, args)
    fieldspec, visible = resolve_placement(req.pdf, req.placement)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        cfg_path = tmp_dir / "pyhanko.yml"
        if visible:
            _write_style(cfg_path, req.image)
        else:
            cfg_path.write_text("{}\n", encoding="utf-8")
        passfile = _resolve_passfile(paths, tmp_dir)
        py_args = _build_pyhanko_args(cfg_path, req, fieldspec, visible=visible)
        cmd = ["pyhanko", *py_args, "pkcs12", "--passfile", str(passfile), req.pdf, req.out, str(paths.cert)]
        res = run_cmd(cmd, check=False)
        sys.stderr.write(f"{res.stdout}{res.stderr}")
        if res.code != 0:
            Path(req.out).unlink(missing_ok=True)
            return res.code
    print(req.out)
    return 0


def _exec_admin(paths: SignPaths, cmd: AdminCmd) -> int:
    a = cmd.args
    handlers: dict[AdminKind, Callable[[], int]] = {
        "init": lambda: exec_init(paths, a[0] if a else "", a[1] if len(a) > 1 else ""),
        "import": lambda: exec_import(paths, a),
        "image": lambda: exec_image(paths, a[0] if a else ""),
        "status": lambda: exec_status(paths),
        "cert": lambda: exec_cert(paths),
    }
    return handlers[cmd.kind]()


def _exec_pdf_target(paths: SignPaths, cmd: PdfTargetCmd) -> int:
    pdf = need_pdf(cmd.pdf)
    if cmd.kind == "fields":
        emit_checked(["pyhanko", "sign", "list", pdf])
        return 0
    trust_args = ["--trust", str(paths.trust)] if paths.trust.is_file() else []
    res = run_cmd(["pyhanko", "sign", "validate", "--pretty-print", "--no-revocation-check", *trust_args, pdf], check=False)
    sys.stdout.write(res.stdout)
    sys.stderr.write(res.stderr)
    return res.code


def _parse_cmd(argv: list[str]) -> PdfSignCmd:
    if not argv or argv[0] in ("", "-h", "--help", "help"):
        return HelpCmd()
    sub, rest = argv[0], tuple(argv[1:])
    table: dict[str, Callable[[tuple[str, ...]], PdfSignCmd]] = {
        "init": lambda r: AdminCmd("init", r),
        "import": lambda r: AdminCmd("import", r),
        "image": lambda r: AdminCmd("image", r),
        "status": lambda r: AdminCmd("status", r),
        "cert": lambda r: AdminCmd("cert", r),
        "fields": lambda r: PdfTargetCmd("fields", r[0] if r else ""),
        "verify": lambda r: PdfTargetCmd("verify", r[0] if r else ""),
        "sign": lambda r: SignDocCmd(args=r),
    }
    parser = table.get(sub)
    if parser is None:
        raise CliError(f"unknown command: {sub}")
    return parser(rest)


def _dispatch(paths: SignPaths, cmd: PdfSignCmd) -> int:
    match cmd:
        case HelpCmd():
            print(USAGE)
            return 0
        case AdminCmd():
            return _exec_admin(paths, cmd)
        case PdfTargetCmd():
            return _exec_pdf_target(paths, cmd)
        case SignDocCmd(args=args):
            return _exec_sign(paths, args)
        case _ as unreachable:
            assert_never(unreachable)


def run_pdfsign(argv: list[str]) -> int:
    """Entrypoint for dots-pdfsign preserving CLI flags, env vars, and exit codes."""
    try:
        return _dispatch(sign_paths(), _parse_cmd(argv))
    except CliError as err:
        if err.message:
            print(f"dots-pdfsign: {err.message}", file=sys.stderr)
        return err.code
