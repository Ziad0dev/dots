#!/usr/bin/env python3
"""Render docs/ as a GitHub wiki."""

from __future__ import annotations

import argparse
import re
import shutil
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote

PAGES: dict[str, str] = {
    "README.md": "Home",
    "install.md": "Getting-Started",
    "workflow.md": "Workflow",
    "architecture.md": "Architecture",
    "modules.md": "System-Modules",
    "services.md": "Services",
    "desktop.md": "Desktop",
    "theming.md": "Theming",
    "development.md": "Development",
    "scripts.md": "Scripts-and-Commands",
    "troubleshooting.md": "Troubleshooting",
    "nix-cheatsheet.md": "Nix-Cheatsheet",
}

SIDEBAR: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("Start", ("Home", "Getting-Started", "Workflow")),
    (
        "Reference",
        ("Architecture", "System-Modules", "Services", "Desktop", "Theming", "Development", "Scripts-and-Commands"),
    ),
    ("Help", ("Troubleshooting", "Nix-Cheatsheet")),
)

LINK = re.compile(r"(!?)\[([^\]]*)\]\(([^)\s]+)\)")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")


@dataclass(frozen=True, slots=True)
class ConvertCtx:
    src: Path
    docs: Path
    names: dict[str, str]
    repo: str
    ref: str


def page_name(md: Path) -> str:
    if md.name in PAGES:
        return PAGES[md.name]
    for line in md.read_text(encoding="utf-8").splitlines():
        if line.startswith("# "):
            words = re.sub(r"[^\w\s-]", "", line[2:]).split()
            return "-".join(w[:1].upper() + w[1:] for w in words)
    return md.stem.replace("_", "-").title()


def _rewrite_repo_link(bang: str, label: str, dest: Path, frag: str, ctx: ConvertCtx) -> str:
    ref_q = quote(ctx.ref, safe="/")
    rel = dest.relative_to(ctx.docs.parent.resolve()).as_posix()
    if bang:
        return f"{bang}[{label}](https://raw.githubusercontent.com/{ctx.repo}/{ref_q}/{rel})"
    kind = "tree" if dest.is_dir() else "blob"
    return f"[{label}](https://github.com/{ctx.repo}/{kind}/{ref_q}/{rel}{frag})"


def _rewrite_link(m: re.Match[str], ctx: ConvertCtx) -> str:
    bang, label, target = m.group(1), m.group(2), m.group(3)
    if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target) or target.startswith("#"):
        return m.group(0)
    path, _, anchor = target.partition("#")
    dest = (ctx.src.parent / path).resolve()
    frag = f"#{anchor}" if anchor else ""
    if dest.suffix == ".md" and dest.parent == ctx.docs.resolve() and dest.name in ctx.names:
        return f"{bang}[{label}]({ctx.names[dest.name]}{frag})"
    try:
        return _rewrite_repo_link(bang, label, dest, frag, ctx)
    except ValueError:
        return m.group(0)


def _is_fence_close(line: str, m: re.Match[str] | None, fchar: str, flen: int) -> bool:
    return bool(m and m.group(1)[0] == fchar and len(m.group(1)) >= flen and not line[m.end() :].strip())


def convert(text: str, ctx: ConvertCtx) -> str:
    out: list[str] = []
    fence_char, fence_len, dropped_h1 = "", 0, False
    for line in text.splitlines():
        m = FENCE.match(line)
        if fence_char:
            if _is_fence_close(line, m, fence_char, fence_len):
                fence_char, fence_len = "", 0
            out.append(line)
        elif m:
            fence_char, fence_len = m.group(1)[0], len(m.group(1))
            out.append(line)
        elif not dropped_h1 and line.startswith("# "):
            dropped_h1 = True
        else:
            out.append(LINK.sub(lambda mm: _rewrite_link(mm, ctx), line))
    return "\n".join(out).lstrip("\n").rstrip() + "\n"


def sidebar(present: set[str]) -> str:
    lines: list[str] = []
    seen: set[str] = set()
    for title, pages in SIDEBAR:
        items = [p for p in pages if p in present]
        if not items:
            continue
        lines.append(f"**{title}**\n")
        lines.extend(f"- [{p.replace('-', ' ')}]({p})" for p in items)
        lines.append("")
        seen.update(items)
    if extra := sorted(present - seen):
        lines.append("**More**\n")
        lines.extend(f"- [{p.replace('-', ' ')}]({p})" for p in extra)
        lines.append("")
    return "\n".join(lines)


def _check_names(sources: list[Path]) -> dict[str, str]:
    names = {md.name: page_name(md) for md in sources}
    seen_pages: dict[str, str] = {}
    for fname, pname in names.items():
        if pname in seen_pages:
            raise SystemExit(f"duplicate wiki page name {pname!r}: {seen_pages[pname]} and {fname}")
        seen_pages[pname] = fname
    return names


def _prepare_out_dir(out_arg: Path, docs: Path) -> None:
    out = out_arg.resolve()
    cwd = Path.cwd().resolve()
    forbidden = {docs, *docs.parents, cwd, *cwd.parents, Path.home().resolve()}
    if out in forbidden:
        raise SystemExit(f"refusing to wipe {out}: it contains the docs or your working directory")
    if out_arg.exists():
        shutil.rmtree(out_arg)
    out_arg.mkdir(parents=True)


def main() -> None:
    ap = argparse.ArgumentParser(description="Render docs/ as a GitHub wiki.")
    ap.add_argument("docs", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--repo", required=True, help="owner/name")
    ap.add_argument("--ref", default="main", help="branch or commit for links back into the repo")
    ap.add_argument("--banner", default=".github/assets/banner.svg", help="repo path of the Home banner, empty to skip")
    a = ap.parse_args()
    docs: Path = a.docs.resolve()
    out_dir: Path = a.out
    repo: str = a.repo
    ref: str = a.ref
    banner_path: str = a.banner
    sources = sorted(docs.glob("*.md"))
    if not sources:
        raise SystemExit(f"no markdown in {docs}")
    names = _check_names(sources)
    _prepare_out_dir(out_dir, docs)
    ref_q = quote(ref, safe="/")
    for md in sources:
        name = names[md.name]
        body = convert(md.read_text(encoding="utf-8"), ConvertCtx(md, docs, names, repo, ref))
        if name == "Home" and banner_path and (docs.parent / banner_path).exists():
            body = f'<p align="center"><img src="https://raw.githubusercontent.com/{repo}/{ref_q}/{banner_path}" alt="dots" width="100%"></p>\n\n' + body
        src = md.relative_to(docs.parent).as_posix()
        body += f"\n---\n<sub>Source: [`{src}`](https://github.com/{repo}/blob/{ref_q}/{src})</sub>\n"
        (out_dir / f"{name}.md").write_text(body, encoding="utf-8")
    (out_dir / "_Sidebar.md").write_text(sidebar(set(names.values())), encoding="utf-8")
    (out_dir / "_Footer.md").write_text(
        f"<sub>Generated from [`docs/`](https://github.com/{repo}/tree/{ref_q}/docs). "
        "Edits made here are overwritten on the next push — change the repo instead.</sub>\n",
        encoding="utf-8",
    )
    print(f"{len(sources)} pages -> {out_dir}")


if __name__ == "__main__":
    main()
