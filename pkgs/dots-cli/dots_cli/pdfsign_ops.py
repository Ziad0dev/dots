"""Certificate, placement, and pyHanko operations for dots-pdfsign."""

from __future__ import annotations

import base64
import getpass
import os
import pwd
import sys
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    CmdSpec,
    atomic_write_bytes,
    atomic_write_text,
    die,
    run_cmd,
    xdg_config_home,
    xdg_data_home,
)
from .pdf_common import emit_checked, forward_fail, last_hit, page_count, page_size

BOX_W = 240.0
BOX_H = 64.0
MARGIN = 36.0

type HAlign = Literal["left", "center", "right"]
type VAlign = Literal["top", "bottom"]

PRESETS: dict[str, tuple[HAlign, VAlign]] = {
    "bottom-right": ("right", "bottom"),
    "bottom-left": ("left", "bottom"),
    "bottom-center": ("center", "bottom"),
    "top-right": ("right", "top"),
    "top-left": ("left", "top"),
    "top-center": ("center", "top"),
}


@dataclass(frozen=True, slots=True)
class SignPaths:
    state_dir: Path
    conf_dir: Path
    cert: Path
    trust: Path
    pass_file: Path
    sig_img: Path


@dataclass(frozen=True, slots=True)
class FieldOrAutoPlace:
    kind: Literal["field_or_auto"] = "field_or_auto"
    field: str = ""


@dataclass(frozen=True, slots=True)
class BoxOrPresetPlace:
    kind: Literal["box_or_preset"] = "box_or_preset"
    page: str = ""
    box: str = ""
    where: str = ""


@dataclass(frozen=True, slots=True)
class AnchorPlace:
    kind: Literal["anchor"] = "anchor"
    text: str = ""


type Placement = FieldOrAutoPlace | BoxOrPresetPlace | AnchorPlace


@dataclass(frozen=True, slots=True)
class SignMeta:
    reason: str = "Signed"
    location: str = ""
    contact: str = ""
    name: str = ""
    tsa_url: str = ""


@dataclass(frozen=True, slots=True)
class SignReq:
    pdf: str
    out: str
    image: str
    certify: bool
    pades: bool
    placement: Placement
    meta: SignMeta


def sign_paths() -> SignPaths:
    state = xdg_data_home() / "dots" / "pdfsign"
    conf = xdg_config_home() / "dots"
    return SignPaths(
        state_dir=state,
        conf_dir=conf,
        cert=state / "signing.p12",
        trust=state / "cert.pem",
        pass_file=conf / "pdfsign.pass",
        sig_img=state / "signature.png",
    )


def _ensure_priv_dirs(paths: SignPaths) -> None:
    for directory in (paths.state_dir, paths.conf_dir):
        directory.mkdir(parents=True, exist_ok=True)
        os.chmod(directory, 0o700)


def exec_init(paths: SignPaths, cn_arg: str, mail_arg: str) -> int:
    if paths.cert.is_file():
        die(f"already initialised at {paths.cert} — move it aside first")
    user = pwd.getpwuid(os.getuid()).pw_name
    cn = cn_arg or user
    mail = mail_arg or f"{user}@localhost"
    if any(ch in cn or ch in mail for ch in ("/", "\n")):
        die("CN and email cannot contain '/' or newlines")
    _ensure_priv_dirs(paths)
    raw_pass = base64.b64encode(os.urandom(32)).decode("ascii").rstrip("=")
    atomic_write_text(paths.pass_file, raw_pass, mode=0o600)
    with tempfile.TemporaryDirectory() as tmp:
        key_pem = str(Path(tmp) / "key.pem")
        req_res = run_cmd(
            [
                "openssl", "req", "-x509", "-newkey", "rsa:4096", "-nodes", "-days", "3650",
                "-keyout", key_pem, "-out", str(paths.trust),
                "-subj", f"/CN={cn}/emailAddress={mail}",
                "-addext", "keyUsage=critical,digitalSignature,nonRepudiation",
            ],
            check=False,
        )
        if req_res.code != 0:
            forward_fail(req_res)
        os.chmod(paths.trust, 0o644)
        emit_checked(
            [
                "openssl", "pkcs12", "-export", "-inkey", key_pem, "-in", str(paths.trust),
                "-name", cn, "-out", str(paths.cert), "-passout", f"file:{paths.pass_file}",
            ],
            quiet_out=True,
        )
        os.chmod(paths.cert, 0o600)
    print(f"cert: {paths.cert}\npublic: {paths.trust}\npass: {paths.pass_file}")
    return 0


def _extract_import_trust(src: str, pw: str, trust_dest: Path) -> None:
    verify = run_cmd(
        ["openssl", "pkcs12", "-in", src, "-nokeys", "-passin", "stdin"],
        check=False,
        spec=CmdSpec(input_text=pw),
    )
    if verify.code != 0:
        die("wrong passphrase or not a PKCS#12 file")
    p12 = run_cmd(
        ["openssl", "pkcs12", "-in", src, "-nokeys", "-clcerts", "-passin", "stdin"],
        check=False,
        spec=CmdSpec(input_text=pw),
    )
    tmp_trust = trust_dest.with_name(f"{trust_dest.name}.tmp")
    x509 = (
        run_cmd(["openssl", "x509", "-out", str(tmp_trust)], check=False, spec=CmdSpec(input_text=p12.stdout))
        if p12.code == 0
        else p12
    )
    if p12.code != 0 or x509.code != 0:
        tmp_trust.unlink(missing_ok=True)
        die(f"could not read the certificate out of {src}")
    os.replace(tmp_trust, trust_dest)
    os.chmod(trust_dest, 0o644)


def _parse_import_args(args: tuple[str, ...]) -> tuple[str, bool]:
    store_pass = False
    src = ""
    for tok in args:
        if tok == "--store-pass":
            store_pass = True
        elif tok.startswith("-"):
            raise CliError(f"unknown option: {tok}")
        else:
            src = tok
    if not src or not Path(src).is_file():
        raise CliError("usage: dots-pdfsign import <file.p12> [--store-pass]")
    return (src, store_pass)


def exec_import(paths: SignPaths, args: tuple[str, ...]) -> int:
    src, store_pass = _parse_import_args(args)
    if paths.cert.is_file():
        die(f"a certificate is already installed ({paths.cert}) — move it aside first")
    _ensure_priv_dirs(paths)
    prompt = f"passphrase for {src}: "
    pw = getpass.getpass(prompt) if sys.stdin.isatty() else sys.stdin.readline().rstrip("\r\n")
    _extract_import_trust(src, pw, paths.trust)
    atomic_write_bytes(paths.cert, Path(src).read_bytes(), mode=0o600)
    paths.pass_file.unlink(missing_ok=True)
    if store_pass:
        atomic_write_text(paths.pass_file, pw, mode=0o600)
        print(f"passphrase stored in {paths.pass_file} (plaintext, mode 600)")
    else:
        print("passphrase not stored: you will be asked each time (or set DOTS_PDFSIGN_PASS)")
    print(f"imported {paths.cert}")
    return 0


def exec_image(paths: SignPaths, src: str) -> int:
    if not src:
        die("usage: dots-pdfsign image <file|->")
    paths.state_dir.mkdir(parents=True, exist_ok=True)
    if src == "-":
        paths.sig_img.unlink(missing_ok=True)
        print("signature image removed")
        return 0
    if not Path(src).is_file():
        die(f"not a file: {src}")
    fd, tmp_path = tempfile.mkstemp(dir=paths.state_dir, prefix=".signature.")
    os.close(fd)
    res = run_cmd(
        ["magick", src, "-fuzz", "18%", "-transparent", "white", "-trim", "+repage", f"png:{tmp_path}"],
        check=False,
    )
    if res.code != 0:
        Path(tmp_path).unlink(missing_ok=True)
        die(f"could not process signature image: {src}")
    os.replace(tmp_path, paths.sig_img)
    print(f"signature image: {paths.sig_img}")
    return 0


def exec_status(paths: SignPaths) -> int:
    if paths.cert.is_file():
        print(f"certificate: {paths.cert}")
        if paths.trust.is_file():
            emit_checked(
                ["openssl", "x509", "-in", str(paths.trust), "-noout", "-subject", "-enddate", "-fingerprint", "-sha256"]
            )
    else:
        print("certificate: none (run: dots-pdfsign init)")
    print(f"image: {paths.sig_img}" if paths.sig_img.is_file() else "image: none")
    return 0


def exec_cert(paths: SignPaths) -> int:
    if not paths.trust.is_file():
        raise CliError("no public certificate on disk")
    print(paths.trust)
    return 0


def _preset_box(pdf: str, page: str, where: str) -> str:
    align = PRESETS.get(where)
    if align is None:
        raise CliError(f"unknown preset: {where}")
    w, h = page_size(pdf, page)
    h_align, v_align = align
    x_map: dict[HAlign, float] = {"left": MARGIN, "center": (w - BOX_W) / 2.0, "right": w - MARGIN - BOX_W}
    x1 = x_map[h_align]
    y1 = (h - MARGIN - BOX_H) if v_align == "top" else MARGIN
    return f"{int(page)}/{x1:.0f},{y1:.0f},{x1 + BOX_W:.0f},{y1 + BOX_H:.0f}"


def _text_box(pdf: str, text: str) -> str:
    pg, _x1, y1_s, x2_s, _y2 = last_hit(pdf, text)
    w, _h = page_size(pdf, pg)
    x = min(float(x2_s) + 8.0, w - 12.0 - BOX_W)
    y = max(float(y1_s) - 3.0, 12.0)
    return f"{int(pg)}/{x:.0f},{y:.0f},{x + BOX_W:.0f},{y + BOX_H:.0f}"


def _empty_field(pdf: str) -> str:
    res = run_cmd(["pyhanko", "sign", "list", pdf], check=False)
    for line in res.stdout.splitlines():
        if line.endswith(":EMPTY"):
            return line.removesuffix(":EMPTY")
    return ""


def resolve_placement(pdf: str, placement: Placement) -> tuple[str, bool]:
    fname = f"Sig-{int(time.time())}"
    match placement:
        case FieldOrAutoPlace(field=field):
            if field:
                return (field, True)
            empty = _empty_field(pdf)
            return (empty, True) if empty else (fname, False)
        case BoxOrPresetPlace(page=pg_opt, box=box, where=where):
            pg = pg_opt or str(page_count(pdf))
            spec = f"{pg}/{box}" if box else _preset_box(pdf, pg, where or "bottom-right")
            return (f"{spec}/{fname}", True)
        case AnchorPlace(text=anchor):
            return (f"{_text_box(pdf, anchor)}/{fname}", True)
        case _ as unreachable:
            assert_never(unreachable)
