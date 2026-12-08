#!/usr/bin/env python3
"""Move pkgs/superwhisper/default.nix to the latest stable Superwhisper.

Reads the stable manifest, downloads the x86_64 archive, checks its
size and SHA-256 against the manifest and its minisign signature against the
pinned release key (the one upstream's installer and updater use), and only
then rewrites `version` and `hash`. Prints the new version, or
nothing when the package is already current. Run with `python3 -I`;
minisign must be on PATH.

Used by .github/workflows/superwhisper-update.yml; works locally too:
  nix shell nixpkgs#minisign -c python3 -I scripts/superwhisper-bump.py
"""

from __future__ import annotations

import base64
import hashlib
import http.client
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import NoReturn
from urllib.parse import urljoin, urlparse

MANIFEST = "https://tux.superwhisper.com/stable.json"
# app/assets/linux-release.pub in every release; a new key fails closed.
PUBLIC_KEY = "RWRmuTeuIEhSvCYQejUR+zzMNsfxAn7pr9iOZ2ZJ9U1/zJwfsqvhzATB"
ARCHES = {"x86_64": "x86_64-linux"}
PACKAGE = Path(__file__).resolve().parent.parent / "pkgs/superwhisper/default.nix"
# Stable releases only; prereleases go to the beta channel.
VERSION = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
MAX_ARCHIVE = 512 * 1024 * 1024
TIMEOUT = 60

type JsonValue = (
    bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
)


def die(msg: str) -> NoReturn:
    print(f"superwhisper-bump: {msg}", file=sys.stderr)
    sys.exit(1)


def trusted(url: str) -> bool:
    # Same rule as upstream's updater: HTTPS on its host or GitHub.
    u = urlparse(url)
    host = u.hostname or ""
    return u.scheme == "https" and (
        host in ("tux.superwhisper.com", "github.com")
        or host.endswith((".github.com", ".githubusercontent.com"))
    )


def _open_https(url: str) -> tuple[http.client.HTTPSConnection, http.client.HTTPResponse]:
    cur = url
    for _ in range(6):
        if not trusted(cur):
            die(f"untrusted URL: {cur}")
        u = urlparse(cur)
        conn = http.client.HTTPSConnection(u.hostname or "", u.port, timeout=TIMEOUT)
        target = u.path + (f"?{u.query}" if u.query else "")
        conn.request("GET", target, headers={"User-Agent": "superwhisper-bump"})
        resp = conn.getresponse()
        if resp.status in (301, 302, 303, 307, 308):
            loc = resp.getheader("Location") or ""
            resp.read()
            conn.close()
            cur = urljoin(cur, loc)
            continue
        if resp.status >= 400:
            conn.close()
            die(f"{cur}: HTTP {resp.status}")
        return conn, resp
    die(f"too many redirects for {url}")


def fetch_text(url: str, limit: int = 1024 * 1024) -> str:
    conn, resp = _open_https(url)
    try:
        data = resp.read(limit + 1)
    finally:
        conn.close()
    if len(data) > limit:
        die(f"{url} is larger than expected")
    return data.decode()


def download(url: str, dest: Path, size: int) -> str:
    if size > MAX_ARCHIVE:
        die(f"archive size {size} is implausible")
    digest = hashlib.sha256()
    got = 0
    conn, resp = _open_https(url)
    try:
        with open(dest, "wb") as out:
            while chunk := resp.read(1 << 20):
                got += len(chunk)
                if got > size:
                    die(f"{url} is larger than the manifest says")
                digest.update(chunk)
                out.write(chunk)
    finally:
        conn.close()
    if got != size:
        die(f"{url}: got {got} bytes, manifest says {size}")
    return digest.hexdigest()


def as_tuple(v: str) -> tuple[int, ...]:
    return tuple(int(p) for p in v.split("."))


def _verify_artifact(
    arch: str, version: str, art: dict[str, JsonValue], tmp: Path
) -> str:
    sha = art.get("sha256")
    size = art.get("size")
    url = art.get("url")
    sig_url = art.get("signature")
    if not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{64}", sha):
        die(f"{arch}: invalid sha256 in manifest")
    if isinstance(size, bool) or not isinstance(size, int) or size <= 0:
        die(f"{arch}: invalid size in manifest")
    name = f"superwhisper-omarchy-{arch}-{version}.tar.zst"
    if not isinstance(url, str) or Path(urlparse(url).path).name != name:
        die(f"{arch}: unexpected archive name in manifest")
    archive = tmp / name
    if download(url, archive, size) != sha:
        die(f"{arch}: SHA-256 does not match the manifest")
    sig = archive.with_suffix(archive.suffix + ".minisig")
    sig.write_text(
        fetch_text(sig_url if isinstance(sig_url, str) else "", 4096),
        encoding="utf-8",
    )
    _check_minisign(arch, version, archive, sig)
    return "sha256-" + base64.b64encode(bytes.fromhex(sha)).decode()


def _check_minisign(arch: str, version: str, archive: Path, sig: Path) -> None:
    res = subprocess.run(
        ["minisign", "-V", "-P", PUBLIC_KEY, "-m", str(archive), "-x", str(sig)],
        capture_output=True,
        text=True,
        timeout=TIMEOUT,
        check=False,
    )
    if res.returncode != 0:
        die(f"{arch}: signature check failed: {res.stderr.strip()}")
    # The signed comment names the version, so an older signed
    # archive can't be passed off as this one.
    if not re.search(
        rf"^Trusted comment:.*\bsuperwhisper-linux {re.escape(version)}(\s|$)",
        res.stdout,
        re.M,
    ):
        die(f"{arch}: signature is not for {version}")


def _write_package(text: str, old_ver_line: str, version: str, hashes: dict[str, str]) -> None:
    new = text.replace(old_ver_line, f'  version = "{version}";', 1)
    for system, sri in hashes.items():
        arch = system.split("-")[0]
        pattern = re.compile(
            re.escape(system)
            + r' = \{\s*arch = "'
            + re.escape(arch)
            + r'";\s*hash = "[^"]+";'
        )
        new, n = pattern.subn(
            lambda mm, sri=sri: re.sub(
                r'hash = "[^"]+"', f'hash = "{sri}"', mm.group(0)
            ),
            new,
        )
        if n != 1:
            die(f"could not find the {system} hash in {PACKAGE}")
    fd, tmpname = tempfile.mkstemp(dir=PACKAGE.parent, prefix=".package.nix.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new)
        os.chmod(tmpname, 0o644)
        os.replace(tmpname, PACKAGE)
    except BaseException:
        os.unlink(tmpname)
        raise


def _fetch_manifest() -> tuple[str, dict[str, JsonValue]]:
    manifest: JsonValue = json.loads(fetch_text(MANIFEST))
    if (
        not isinstance(manifest, dict)
        or manifest.get("schema") != 1
        or manifest.get("channel") != "stable"
    ):
        die("unexpected manifest schema or channel")
    version = manifest.get("version")
    if not isinstance(version, str) or not VERSION.match(version):
        die(f"invalid version in manifest: {version!r}")
    raw_arts = manifest.get("artifacts")
    return version, raw_arts if isinstance(raw_arts, dict) else {}


def main() -> None:
    text = PACKAGE.read_text(encoding="utf-8")
    m = re.search(r'^  version = "([^"]+)";$', text, re.M)
    if not m:
        die(f"no version line in {PACKAGE}")
    version, arts = _fetch_manifest()
    if as_tuple(version) <= as_tuple(m.group(1)):
        return  # current, or the manifest went backwards: never downgrade

    hashes: dict[str, str] = {}
    with tempfile.TemporaryDirectory() as tmp:
        for arch, system in ARCHES.items():
            art = arts.get(arch)
            if not isinstance(art, dict):
                die(f"release {version} has no {arch} build")
            hashes[system] = _verify_artifact(arch, version, art, Path(tmp))

    _write_package(text, m.group(0), version, hashes)
    print(version)


if __name__ == "__main__":
    main()
