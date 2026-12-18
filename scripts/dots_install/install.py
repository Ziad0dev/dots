"""Execution pipeline: repo prep, disko format, nixos-install, and post-install setup."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from dots_install.models import InstallOptions, InstallPlan, TargetSystem
from dots_install.scaffold import scaffold_darwin_host, scaffold_host

DISK_KEY_PATH = Path("/tmp/dots-disk.key")
TARGET_ROOT = Path("/mnt")
USER_UID = 1000
USER_GID = 100


def _is_dots_repo(path: Path) -> bool:
    return (path / "flake.nix").is_file() and (path / "lib" / "disko.nix").is_file()


def prepare_repo(opts: InstallOptions) -> tuple[Path, bool]:
    """Return (repo_path, is_temp_dir) for scaffolding and nixos-install."""
    if opts.repo_dir is not None:
        resolved = opts.repo_dir.resolve()
        if not _is_dots_repo(resolved):
            raise ValueError(f"not a dots repo: {resolved}")
        return (resolved, False)

    cwd = Path.cwd().resolve()
    if _is_dots_repo(cwd):
        return (cwd, False)

    tmp_dir = Path(tempfile.mkdtemp(prefix="dots-install-"))
    clone_target = tmp_dir / "dots"
    subprocess.run(["git", "clone", "--", opts.repo_url, str(clone_target)], check=True)
    return (clone_target, True)


def check_safety(plan: InstallPlan, opts: InstallOptions) -> None:
    """Enforce UEFI, unmounted-disk, and Windows-disk safety guards."""
    if not plan.hardware.is_uefi:
        raise RuntimeError("UEFI boot is required (/sys/firmware/efi not found)")
    if plan.disk.mounted:
        raise RuntimeError(f"target disk {plan.disk.dev_path} has mounted partitions; unmount first")
    allow_win = opts.allow_windows or os.environ.get("DOTS_ALLOW_WINDOWS") == "1"
    if plan.disk.has_windows and not allow_win:
        raise RuntimeError(
            f"target disk {plan.disk.dev_path} appears to contain Windows (pass --allow-windows to override)"
        )


def _write_mode_file(path: Path, content: str, mode: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() or path.is_symlink():
        path.unlink()
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(str(path), flags, mode)
    try:
        os.fchmod(fd, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
    except BaseException:
        if path.exists():
            path.unlink()
        raise


def _nix_env() -> dict[str, str]:
    env = os.environ.copy()
    existing = env.get("NIX_CONFIG", "").strip()
    extra = "experimental-features = nix-command flakes"
    env["NIX_CONFIG"] = f"{existing}\n{extra}" if existing else extra
    return env


def _run_disko(repo_dir: Path, plan: InstallPlan) -> None:
    _write_mode_file(DISK_KEY_PATH, plan.disk_password, 0o600)
    flake_ref = f"path:{repo_dir}#{plan.hostname}"
    try:
        subprocess.run(
            ["disko", "--mode", "destroy,format,mount", "--flake", flake_ref],
            env=_nix_env(),
            check=True,
        )
    finally:
        if DISK_KEY_PATH.exists():
            DISK_KEY_PATH.unlink()


def _set_user_password(plan: InstallPlan) -> None:
    if plan.impermanence:
        proc = subprocess.run(
            ["mkpasswd", "-m", "yescrypt", "--stdin"],
            input=plan.user_password + "\n",
            capture_output=True,
            text=True,
            check=True,
        )
        hash_path = TARGET_ROOT / "persist" / "var" / "lib" / "dots" / "user-password.hash"
        _write_mode_file(hash_path, proc.stdout, 0o400)
        return

    subprocess.run(
        ["nixos-enter", "--root", str(TARGET_ROOT), "--", "chpasswd"],
        input=f"{plan.username}:{plan.user_password}\n",
        text=True,
        check=True,
    )


def _install_age_key(plan: InstallPlan) -> None:
    if plan.age_key is None:
        return
    if not plan.age_key.is_file():
        raise FileNotFoundError(f"age key not found: {plan.age_key}")
    prefix = TARGET_ROOT / "persist" if plan.impermanence else TARGET_ROOT
    dest = prefix / "var" / "lib" / "sops-nix" / "key.txt"
    _write_mode_file(dest, plan.age_key.read_text(encoding="utf-8"), 0o600)


def _chown_tree(root: Path, uid: int, gid: int) -> None:
    os.chown(root, uid, gid)
    for dirpath, dirnames, filenames in os.walk(root):
        base = Path(dirpath)
        for name in dirnames:
            os.lchown(base / name, uid, gid)
        for name in filenames:
            os.lchown(base / name, uid, gid)


def _copy_repo_to_target(repo_dir: Path, plan: InstallPlan) -> None:
    dest = TARGET_ROOT / "home" / plan.username / "dots"
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(repo_dir, dest, symlinks=True)
    _chown_tree(dest.parent, USER_UID, USER_GID)


def _print_summary(plan: InstallPlan, host_dir: Path) -> None:
    print(f"\nInstall plan for '{plan.hostname}' ({plan.hardware.system}):")
    nvme_tag = " [M.2 NVMe]" if plan.disk.is_nvme else ""
    print(
        f"  Disk:        {plan.disk.dev_path} -> {plan.disk.config_device} "
        f"({plan.disk.size_gib:.1f} GiB){nvme_tag}"
    )
    print(f"  GPU:         {plan.hardware.gpu}")
    print(f"  LAN iface:   {plan.hardware.lan_interface}")
    print(f"  Form factor: {'laptop' if plan.hardware.is_laptop else 'desktop'}")
    print(f"  Layout:      btrfs on LUKS2 ({'impermanent' if plan.impermanence else 'persistent'})")
    print(f"  Swap part:   {plan.swap or 'none (zram only)'}")
    print(f"  Timezone:    {plan.timezone}")
    print(f"  Host files:  {host_dir}")


def prepare_darwin_repo(opts: InstallOptions) -> Path:
    """Ensure ~/dots (or --repo) exists on macOS."""
    target = opts.repo_dir.resolve() if opts.repo_dir is not None else (Path.home() / "dots")
    if _is_dots_repo(target):
        return target
    if target.exists():
        raise ValueError(f"path exists and is not a dots repo: {target}")
    subprocess.run(["git", "clone", "--", opts.repo_url, str(target)], check=True)
    return target


def _darwin_switch_cmd(flake_ref: str) -> list[str]:
    if (dr := shutil.which("darwin-rebuild")) is not None:
        return ["sudo", "--preserve-env=NIX_CONFIG", dr, "switch", "--flake", flake_ref]
    nix_bin = shutil.which("nix") or "nix"
    return [
        "sudo",
        "--preserve-env=NIX_CONFIG",
        nix_bin,
        "--extra-experimental-features",
        "nix-command flakes",
        "run",
        "github:nix-darwin/nix-darwin/master",
        "--",
        "switch",
        "--flake",
        flake_ref,
    ]


def execute_darwin_install(
    repo_dir: Path,
    hostname: str,
    system: TargetSystem,
    opts: InstallOptions,
) -> None:
    """Scaffold (if needed) and switch a macOS machine to 1-to-1 nix-darwin dots."""
    if hostname != "mac":
        host_dir = scaffold_darwin_host(
            repo_dir, hostname, system, username=opts.username, force=opts.force_host
        )
        print(f"Scaffolded macOS host: {host_dir}")

    flake_ref = f"path:{repo_dir}#{hostname}"
    print(f"\nmacOS install plan ({system}):")
    print(f"  Repo:   {repo_dir}")
    print(f"  Target: darwinConfigurations.{hostname}")
    if opts.dry_run or opts.scaffold_only:
        print("\nDry-run / scaffold-only mode: stopping before darwin-rebuild switch.")
        return

    subprocess.run(_darwin_switch_cmd(flake_ref), env=_nix_env(), check=True)
    print("\nmacOS setup complete! Future updates: darwin-rebuild switch --flake ~/dots#" + hostname)


def execute_install(repo_dir: Path, plan: InstallPlan, opts: InstallOptions) -> None:
    """Scaffold the host, format with disko, install NixOS, and configure target state."""
    host_dir = scaffold_host(repo_dir, plan, force=opts.force_host)
    _print_summary(plan, host_dir)
    if opts.dry_run or opts.scaffold_only:
        print("\nDry-run / scaffold-only mode: stopping before disk format and nixos-install.")
        return

    _run_disko(repo_dir, plan)
    if plan.impermanence:
        _set_user_password(plan)
    _install_age_key(plan)

    flake_ref = f"path:{repo_dir}#{plan.hostname}"
    subprocess.run(
        ["nixos-install", "--no-root-passwd", "--root", str(TARGET_ROOT), "--flake", flake_ref],
        env=_nix_env(),
        check=True,
    )
    if not plan.impermanence:
        _set_user_password(plan)
    if not opts.no_copy_repo:
        _copy_repo_to_target(repo_dir, plan)

    print("\nInstallation complete!")
    print(f"  Repo copied to: /home/{plan.username}/dots (run 'nh os switch ~/dots' after boot)")
    print("  Next steps:     reboot, enroll Secure Boot if desired (docs/secure-boot.md),")
    print("                  and commit/push hosts/" + plan.hostname + " when ready.")
    if opts.reboot:
        subprocess.run(["systemctl", "reboot"], check=True)
