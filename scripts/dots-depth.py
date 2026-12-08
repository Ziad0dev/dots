#!/usr/bin/env python3
"""Depth wallpapers (after Ryoku's Stage): cut the subject out of a wallpaper
so Rise can draw it over the desktop clock and widgets.

    dots-depth <image>     print the cut-out's path, making it first if needed
    dots-depth --cached <image>   print it only if it already exists

The cut-out is the wallpaper at full size with everything but the subject
transparent, cached in ~/.cache/dots/depth/<key>.png (the key covers the
file's real path, size and mtime, so an edited file gets a new one). A
wallpaper with no clear subject (the mask covers under 2 % or over 85 % of
the picture) gets a <key>.none marker instead and exits 3, so it isn't tried
again. Videos exit 4. The model is rembg's isnet-general-use, pinned in the
Nix store (U2NET_HOME), so nothing is downloaded at run time.

Run it at idle priority; Rise does (systemd-run, Nice=19, idle IO).
"""

from __future__ import annotations

import fcntl
import hashlib
import importlib
import os
import sys
import tempfile
from pathlib import Path
from typing import Protocol, cast

VIDEO = {".mp4", ".webm", ".mkv", ".mov", ".m4v"}
# the mask is computed on a copy this size (long edge), then scaled back up
WORK_EDGE = 1600
# the saved cut-out's long edge, at most
MAX_EDGE = 3840
MIN_COVER, MAX_COVER = 0.02, 0.85


class _PilImage(Protocol):
    size: tuple[int, int]

    def __enter__(self) -> _PilImage: ...
    def __exit__(self, *args: object) -> None: ...
    def seek(self, frame: int) -> None: ...
    def convert(self, mode: str) -> _PilImage: ...
    def copy(self) -> _PilImage: ...
    def thumbnail(self, size: tuple[int, int], resample: object) -> None: ...
    def histogram(self) -> list[int]: ...
    def resize(self, size: tuple[int, int], resample: object) -> _PilImage: ...
    def filter(self, flt: object) -> _PilImage: ...
    def putalpha(self, alpha: _PilImage) -> None: ...
    def save(
        self, fp: str, fmt: str, *, optimize: bool, compress_level: int
    ) -> None: ...


class _Resampling(Protocol):
    LANCZOS: object


class _PilImageMod(Protocol):
    Resampling: _Resampling

    def open(self, fp: Path) -> _PilImage: ...
    def fromarray(self, obj: object, mode: str) -> _PilImage: ...


class _PilFilterMod(Protocol):
    def GaussianBlur(self, radius: float) -> object: ...


class _RembgMod(Protocol):
    def new_session(self, model_name: str) -> object: ...
    def remove(
        self,
        data: _PilImage,
        *,
        session: object,
        only_mask: bool,
        post_process_mask: bool,
    ) -> _PilImage: ...


class _NdArray(Protocol):
    def max(self) -> float: ...
    def ravel(self) -> object: ...
    def __setitem__(self, idx: int, val: int) -> None: ...
    def __gt__(self, other: int) -> object: ...
    def __ge__(self, other: float) -> object: ...
    def astype(self, dtype: object) -> object: ...


class _NumpyMod(Protocol):
    uint8: object

    def asarray(self, obj: object) -> _NdArray: ...
    def bincount(self, arr: object) -> _NdArray: ...
    def flatnonzero(self, arr: object) -> object: ...
    def isin(self, arr: object, test: object) -> object: ...
    def where(self, cond: object, x: object, y: int) -> _NdArray: ...


class _SkimageMeasureMod(Protocol):
    def label(self, arr: object, *, connectivity: int) -> _NdArray: ...


class _ScipyNdimageMod(Protocol):
    def binary_dilation(self, arr: object, *, iterations: int) -> object: ...


def cache_dir() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    d = Path(base) / "dots" / "depth"
    d.mkdir(parents=True, exist_ok=True)
    return d


def key_for(path: Path) -> str:
    st = path.stat()
    raw = f"{path}\0{st.st_size}\0{st.st_mtime_ns}".encode()
    return hashlib.sha256(raw).hexdigest()[:32]


def atomic_save(img: _PilImage, dest: Path) -> None:
    fd, tmp = tempfile.mkstemp(dir=dest.parent, prefix=".depth-", suffix=".png")
    os.close(fd)
    try:
        img.save(tmp, "PNG", optimize=False, compress_level=3)
        os.replace(tmp, dest)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def keep_main(mask: _PilImage) -> _PilImage:
    """Only the subject's own pieces: the model often adds loose bits of the
    background (a lit window, a sign) that float oddly over the widgets.
    Keeps the connected regions at least 15 % the size of the largest."""
    np = cast(_NumpyMod, importlib.import_module("numpy"))
    pil_image = cast(_PilImageMod, importlib.import_module("PIL.Image"))
    sk_measure = cast(
        _SkimageMeasureMod, importlib.import_module("skimage.measure")
    )
    ndimage = cast(_ScipyNdimageMod, importlib.import_module("scipy.ndimage"))

    a = np.asarray(mask)
    labels = sk_measure.label(a > 127, connectivity=2)
    if labels.max() == 0:
        return mask
    sizes = np.bincount(labels.ravel())
    sizes[0] = 0
    keep = np.isin(labels, np.flatnonzero(sizes >= 0.15 * sizes.max()))
    # grow the kept area a little, so the soft edge around it survives
    keep = ndimage.binary_dilation(keep, iterations=3)
    return pil_image.fromarray(np.where(keep, a, 0).astype(np.uint8), "L")


def make(src: Path, out: Path, none: Path) -> int:
    # heavy imports only when there's work to do
    pil_image = cast(_PilImageMod, importlib.import_module("PIL.Image"))
    pil_filter = cast(
        _PilFilterMod, importlib.import_module("PIL.ImageFilter")
    )
    rembg = cast(_RembgMod, importlib.import_module("rembg"))

    with pil_image.open(src) as im:
        im.seek(0)  # an animated GIF/WebP: its first frame
        full = im.convert("RGB")
    work = full.copy()
    work.thumbnail((WORK_EDGE, WORK_EDGE), pil_image.Resampling.LANCZOS)

    session = rembg.new_session("isnet-general-use")
    mask = rembg.remove(
        work, session=session, only_mask=True, post_process_mask=True
    )
    mask = keep_main(mask.convert("L"))

    hist = mask.histogram()
    cover = sum(hist[128:]) / max(1, sum(hist))
    if not (MIN_COVER <= cover <= MAX_COVER):
        none.touch()
        print(
            f"dots-depth: no clear subject ({cover:.1%} of the picture)",
            file=sys.stderr,
        )
        return 3

    # back to full size, edges softened a touch so the seam doesn't show
    mask = mask.resize(full.size, pil_image.Resampling.LANCZOS).filter(
        pil_filter.GaussianBlur(1.2)
    )
    cut = full.convert("RGBA")
    cut.putalpha(mask)
    # no screen draws it bigger; an 8K wallpaper's cut-out was 63 MB. Same
    # aspect, so it still lines up with the wallpaper (both are cropped to fill)
    cut.thumbnail((MAX_EDGE, MAX_EDGE), pil_image.Resampling.LANCZOS)
    atomic_save(cut, out)
    return 0


def _validate_path(raw: str) -> tuple[Path | None, int]:
    try:
        cand = Path(raw).expanduser().resolve(strict=True)
    except OSError:
        print(f"dots-depth: no such file: {raw}", file=sys.stderr)
        return None, 2
    if not cand.is_file():
        print(f"dots-depth: not a file: {cand}", file=sys.stderr)
        return None, 2
    if cand.suffix.lower() in VIDEO:
        return None, 4
    return cand, 0


def _resolve_input(argv: list[str]) -> tuple[bool, Path | None, int]:
    cached_only = False
    args = argv[1:]
    if args and args[0] == "--cached":
        cached_only, args = True, args[1:]
    if len(args) != 1:
        print("usage: dots-depth [--cached] <image>", file=sys.stderr)
        return cached_only, None, 2
    src, rc = _validate_path(args[0])
    return cached_only, src, rc


def _check_cache(out: Path, none: Path) -> int | None:
    if out.is_file():
        print(out)
        return 0
    if none.exists():
        return 3
    return None


def _run_locked(d: Path, src: Path, out: Path, none: Path) -> int:
    # one cut at a time: a second request for the same file waits, then
    # finds the first one's result
    with open(d / ".lock", "w", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        cached = _check_cache(out, none)
        if cached is not None:
            return cached
        rc = make(src, out, none)
    if rc == 0:
        print(out)
    return rc


def main(argv: list[str]) -> int:
    cached_only, src, err = _resolve_input(argv)
    if src is None:
        return err
    d = cache_dir()
    key = key_for(src)
    out, none = d / f"{key}.png", d / f"{key}.none"
    cached = _check_cache(out, none)
    if cached is not None:
        return cached
    if cached_only:
        return 1
    return _run_locked(d, src, out, none)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
