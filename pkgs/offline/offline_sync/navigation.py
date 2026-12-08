"""Navigation: OSM extracts, Valhalla routing tiles, and Photon place search."""

from __future__ import annotations

import contextlib
import email.utils
import json
import os
import shutil
import subprocess
import time
import urllib.request
from pathlib import Path
from typing import IO

from offline_sync.common import (
    GEOFABRIK,
    NET_ERRORS,
    PHOTON_DUMP_VERSION,
    PHOTON_DUMPS,
    USER_AGENT,
    JsonDict,
    aria2,
    as_str,
    check_http_url,
    fetch,
    file_hash,
    get_dict,
    get_list,
    log,
)


def md5sum(path: Path) -> str:
    return file_hash(path, "md5")


def _probe_checked(url: str, target: Path) -> tuple[bool, int, float, str]:
    check_http_url(url)
    request = urllib.request.Request(url, method="HEAD", headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:
        size = int(response.headers.get("Content-Length") or 0)
        stamp = response.headers.get("Last-Modified")
    modified = email.utils.parsedate_to_datetime(stamp).timestamp() if stamp else time.time()
    if target.exists():
        stat = target.stat()
        if stat.st_size == size and abs(stat.st_mtime - modified) < 2:
            return True, size, modified, ""
    md5 = fetch(url + ".md5").decode("utf-8").split()[0]
    return False, size, modified, md5


def _commit_part(part: Path, target: Path, modified: float) -> None:
    os.utime(part, (modified, modified))
    os.replace(part, target)
    log(f"✓ {target.name}")


def _try_reuse_md5_part(part: Path, target: Path, md5: str, modified: float) -> bool:
    if not part.exists() or part.with_name(part.name + ".aria2").exists():
        return False
    if md5sum(part) == md5:
        _commit_part(part, target, modified)
        return True
    part.unlink()
    return False


def _download_md5_part(url: str, target: Path, limit: str, md5: str, modified: float) -> bool:
    part = target.with_name(target.name + ".part")
    if not aria2(url, target.parent, limit, f"--out={part.name}"):
        log(f"! {target.name}: download failed; it resumes on the next run")
        return False
    if md5sum(part) != md5:
        log(f"! {target.name}: checksum mismatch; fetched again on the next run")
        part.unlink()
        return False
    _commit_part(part, target, modified)
    return True


def fetch_checked(url: str, target: Path, limit: str) -> bool:
    """Download `url` to `target` when changed, verified against its `.md5`."""
    try:
        current, size, modified, md5 = _probe_checked(url, target)
    except NET_ERRORS as error:
        log(f"! {target.name}: {error}; keeping what is on disk")
        return False
    if current:
        return True
    part = target.with_name(target.name + ".part")
    if _try_reuse_md5_part(part, target, md5, modified):
        return True
    log(f"↓ {target.name} ({size / 2**20:.0f} MiB)")
    return _download_md5_part(url, target, limit, md5, modified)


def inputs_stamp(paths: list[Path]) -> str:
    return json.dumps([[p.name, p.stat().st_size, int(p.stat().st_mtime)] for p in paths])


def swap(new: Path, live: Path) -> None:
    """Put a finished build in place of the old one."""
    old = live.with_name(live.name + ".old")
    shutil.rmtree(old, ignore_errors=True)
    had_live = live.exists()
    if had_live:
        live.rename(old)
    try:
        new.rename(live)
    except OSError:
        if had_live and old.exists() and not live.exists():
            old.rename(live)
        raise
    shutil.rmtree(old, ignore_errors=True)


def restart(unit: str) -> None:
    # allowed for this user by the module's polkit rule
    subprocess.run(["systemctl", "restart", "--no-block", unit], check=False)


def _valhalla_config(at: Path, listen: str) -> str:
    return subprocess.run(
        [
            "valhalla_build_config",
            "--mjolnir-tile-dir", str(at / "tiles"),
            "--mjolnir-tile-extract", str(at / "tiles.tar"),
            "--mjolnir-admin", str(at / "admins.sqlite"),
            "--mjolnir-timezone", str(at / "timezones.sqlite"),
            "--mjolnir-traffic-extract", str(at / "traffic.tar"),
            "--httpd-service-listen", listen,
        ],
        capture_output=True,
        text=True,
        check=True,
    ).stdout


class _ToolFailedError(Exception):
    def __init__(self, tool: str, returncode: int) -> None:
        super().__init__(f"{tool} failed (exit {returncode})")
        self.tool = tool
        self.returncode = returncode


def _run_logged(cmd: list[str], out: IO[str]) -> None:
    res = subprocess.run(cmd, check=False, stdout=out, stderr=subprocess.STDOUT)
    if res.returncode != 0:
        raise _ToolFailedError(Path(cmd[0]).name, res.returncode)


def _run_valhalla_tools(new: Path, build: Path, pbfs: list[Path], build_log: Path) -> None:
    with build_log.open("w", encoding="utf-8") as out:
        sources = [str(p) for p in pbfs]
        if len(sources) > 1:
            merged = new / "merged.osm.pbf"
            _run_logged(["osmium", "merge", "--overwrite", "-o", str(merged), *sources], out)
            sources = [str(merged)]
        for tool in ("valhalla_build_admins", "valhalla_build_tiles"):
            _run_logged([tool, "-c", str(build), *sources], out)
        _run_logged(["valhalla_build_extract", "-c", str(build), "-v"], out)


def build_routing(nav: JsonDict, pbfs: list[Path]) -> bool:
    root = Path(as_str(nav.get("dir")))
    listen = as_str(nav.get("listen"))
    regions = [as_str(r) for r in get_list(nav, "regions")]
    live, new = root / "valhalla", root / "valhalla.new"
    shutil.rmtree(new, ignore_errors=True)
    new.mkdir(parents=True)
    build = new / "build.json"
    build.write_text(_valhalla_config(new, listen), encoding="utf-8")
    build_log = root / "valhalla-build.log"
    log(f"  building routing tiles for {', '.join(regions)} (log: {build_log})")
    try:
        _run_valhalla_tools(new, build, pbfs, build_log)
    except _ToolFailedError as error:
        log(f"! routing tiles: {error.tool} failed (exit {error.returncode}); keeping the previous ones")
        shutil.rmtree(new, ignore_errors=True)
        return False
    (new / "merged.osm.pbf").unlink(missing_ok=True)
    shutil.rmtree(new / "tiles", ignore_errors=True)
    build.unlink()
    (new / "valhalla.json").write_text(_valhalla_config(live, listen), encoding="utf-8")
    (new / "inputs.json").write_text(inputs_stamp(pbfs), encoding="utf-8")
    swap(new, live)
    log("✓ routing tiles")
    return True


def _terminate_proc(proc: subprocess.Popen[bytes] | None) -> None:
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def _pipe_one_dump(dump: Path, idx: int, stdin: IO[bytes]) -> None:
    unpack = subprocess.Popen(["zstd", "-dc", str(dump)], stdout=subprocess.PIPE)
    try:
        stdout = unpack.stdout
        if stdout is None:
            raise RuntimeError(f"can't read {dump.name}")
        for line_no, line in enumerate(stdout):
            if line_no == 0 and idx > 0 and b'"NominatimDumpFile"' in line:
                continue
            stdin.write(line)
        stdout.close()
        if unpack.wait() != 0:
            raise RuntimeError(f"can't unpack {dump.name}")
    except (OSError, RuntimeError):
        _terminate_proc(unpack)
        raise


def _stream_dumps(importer: subprocess.Popen[bytes], dumps: list[Path]) -> None:
    stdin = importer.stdin
    if stdin is None:
        raise RuntimeError("photon importer stdin unavailable")
    try:
        for idx, dump in enumerate(dumps):
            _pipe_one_dump(dump, idx, stdin)
        stdin.close()
        if importer.wait() != 0:
            raise RuntimeError("photon import failed")
    except (OSError, RuntimeError):
        with contextlib.suppress(OSError):
            stdin.close()
        _terminate_proc(importer)
        raise


def build_search(nav: JsonDict, dumps: list[Path]) -> bool:
    root = Path(as_str(nav.get("dir")))
    regions = [as_str(r) for r in get_list(nav, "regions")]
    languages = [as_str(lang) for lang in get_list(nav, "languages")]
    live, new = root / "photon", root / "photon.new"
    shutil.rmtree(new, ignore_errors=True)
    new.mkdir(parents=True)
    log(f"  building the place index for {', '.join(regions)}")
    importer = subprocess.Popen(
        [
            "offline-photon", "import", "-import-file", "-",
            "-data-dir", str(new), "-languages", ",".join(languages),
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        env=dict(os.environ, JAVA_OPTS="-Xmx4g"),
    )
    try:
        _stream_dumps(importer, dumps)
    except (OSError, RuntimeError) as error:
        log(f"! place index: {error}; keeping the previous one")
        shutil.rmtree(new, ignore_errors=True)
        return False
    (new / "inputs.json").write_text(inputs_stamp(dumps), encoding="utf-8")
    swap(new, live)
    log("✓ place index")
    return True


def _is_stale(built: Path, sources: list[Path]) -> bool:
    stamp = built / "inputs.json"
    return bool(sources) and (
        not stamp.exists() or stamp.read_text(encoding="utf-8") != inputs_stamp(sources)
    )


def _fetch_region_inputs(data: Path, regions: list[str], limit: str) -> tuple[list[Path], list[Path]]:
    pbfs: list[Path] = []
    dumps: list[Path] = []
    for region in regions:
        name = region.rsplit("/", 1)[-1]
        pbf = data / f"{name}-latest.osm.pbf"
        dump = data / f"photon-dump-{name}.jsonl.zst"
        fetch_checked(f"{GEOFABRIK}/{region}-latest.osm.pbf", pbf, limit)
        fetch_checked(
            f"{PHOTON_DUMPS}/{region}/photon-dump-{name}-{PHOTON_DUMP_VERSION}-latest.jsonl.zst",
            dump,
            limit,
        )
        if pbf.exists():
            pbfs.append(pbf)
        if dump.exists():
            dumps.append(dump)
    return pbfs, dumps


def sync_navigation(config: JsonDict) -> None:
    nav = get_dict(config, "navigation")
    root = Path(as_str(nav.get("dir")))
    data = root / "osm"
    data.mkdir(parents=True, exist_ok=True)
    regions = [as_str(r) for r in get_list(nav, "regions")]
    pbfs, dumps = _fetch_region_inputs(data, regions, as_str(config.get("downloadLimit")))
    on_disk = set(data.glob("*.osm.pbf")) | set(data.glob("photon-dump-*.jsonl.zst"))
    for old in sorted(on_disk - set(pbfs) - set(dumps)):
        log(f"  removing {old.name} (no longer configured)")
        old.unlink()
    if _is_stale(root / "valhalla", pbfs) and build_routing(nav, pbfs):
        restart("offline-routing.service")
    if _is_stale(root / "photon", dumps) and build_search(nav, dumps):
        restart("offline-search.service")
