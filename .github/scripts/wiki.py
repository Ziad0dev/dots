#!/usr/bin/env python3
import argparse
import re
import shutil
from pathlib import Path
from urllib.parse import quote

PAGES = {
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

SIDEBAR = [
    ("Start", ["Home", "Getting-Started", "Workflow"]),
    ("Reference", ["Architecture", "System-Modules", "Services", "Desktop", "Theming", "Development", "Scripts-and-Commands"]),
    ("Help", ["Troubleshooting", "Nix-Cheatsheet"]),
]

LINK = re.compile(r"(!?)\[([^\]]*)\]\(([^)\s]+)\)")
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")


def page_name(md):
    if md.name in PAGES:
        return PAGES[md.name]
    for line in md.read_text(encoding="utf-8").splitlines():
        if line.startswith("# "):
            words = re.sub(r"[^\w\s-]", "", line[2:]).split()
            return "-".join(w[:1].upper() + w[1:] for w in words)
    return md.stem.replace("_", "-").title()


def convert(text, src, docs, names, repo, ref):
    ref_q = quote(ref, safe="/")
    blob = f"https://github.com/{repo}/blob/{ref_q}"
    tree = f"https://github.com/{repo}/tree/{ref_q}"
    raw = f"https://raw.githubusercontent.com/{repo}/{ref_q}"
    root = docs.parent

    def fix(m):
        bang, label, target = m.groups()
        if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target) or target.startswith("#"):
            return m.group(0)
        path, _, anchor = target.partition("#")
        dest = (src.parent / path).resolve()
        frag = f"#{anchor}" if anchor else ""
        if dest.suffix == ".md" and dest.parent == docs.resolve() and dest.name in names:
            return f"{bang}[{label}]({names[dest.name]}{frag})"
        try:
            rel = dest.relative_to(root.resolve()).as_posix()
        except ValueError:
            return m.group(0)
        if bang:
            return f"{bang}[{label}]({raw}/{rel})"
        base = tree if dest.is_dir() else blob
        return f"[{label}]({base}/{rel}{frag})"

    out, fence_char, fence_len, dropped_h1 = [], "", 0, False
    for line in text.splitlines():
        m = FENCE.match(line)
        if not fence_char and m:
            fence_char, fence_len = m.group(1)[0], len(m.group(1))
            out.append(line)
            continue
        if fence_char:
            if m and m.group(1)[0] == fence_char and len(m.group(1)) >= fence_len and not line[m.end():].strip():
                fence_char, fence_len = "", 0
            out.append(line)
            continue
        if not dropped_h1 and line.startswith("# "):
            dropped_h1 = True
            continue
        out.append(LINK.sub(fix, line))
    while out and not out[0].strip():
        out.pop(0)
    return "\n".join(out).rstrip() + "\n"


def sidebar(present):
    lines, seen = [], set()
    for title, pages in SIDEBAR:
        items = [p for p in pages if p in present]
        if not items:
            continue
        lines.append(f"**{title}**\n")
        lines += [f"- [{p.replace('-', ' ')}]({p})" for p in items]
        lines.append("")
        seen.update(items)
    extra = sorted(present - seen)
    if extra:
        lines.append("**More**\n")
        lines += [f"- [{p.replace('-', ' ')}]({p})" for p in extra]
        lines.append("")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description="Render docs/ as a GitHub wiki.")
    ap.add_argument("docs", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--repo", required=True, help="owner/name")
    ap.add_argument("--ref", default="main", help="branch or commit for links back into the repo")
    ap.add_argument("--banner", default=".github/assets/banner.svg", help="repo path of the Home banner, empty to skip")
    a = ap.parse_args()

    docs = a.docs.resolve()
    sources = sorted(docs.glob("*.md"))
    if not sources:
        raise SystemExit(f"no markdown in {docs}")
    names = {md.name: page_name(md) for md in sources}
    seen_pages = {}
    for fname, pname in names.items():
        if pname in seen_pages:
            raise SystemExit(f"duplicate wiki page name {pname!r}: {seen_pages[pname]} and {fname}")
        seen_pages[pname] = fname

    # the output dir is wiped first; refuse the ones that would take the
    # source (or the directory you're standing in) with them
    out = a.out.resolve()
    cwd = Path.cwd().resolve()
    if out == docs or out in docs.parents or out == cwd or out in cwd.parents or out == Path.home().resolve():
        raise SystemExit(f"refusing to wipe {out}: it contains the docs or your working directory")
    if a.out.exists():
        shutil.rmtree(a.out)
    a.out.mkdir(parents=True)

    ref_q = quote(a.ref, safe="/")
    for md in sources:
        name = names[md.name]
        body = convert(md.read_text(encoding="utf-8"), md, docs, names, a.repo, a.ref)
        if name == "Home" and a.banner and (docs.parent / a.banner).exists():
            body = f'<p align="center"><img src="https://raw.githubusercontent.com/{a.repo}/{ref_q}/{a.banner}" alt="dots" width="100%"></p>\n\n' + body
        src = md.relative_to(docs.parent).as_posix()
        body += f"\n---\n<sub>Source: [`{src}`](https://github.com/{a.repo}/blob/{ref_q}/{src})</sub>\n"
        (a.out / f"{name}.md").write_text(body, encoding="utf-8")

    present = set(names.values())
    (a.out / "_Sidebar.md").write_text(sidebar(present), encoding="utf-8")
    (a.out / "_Footer.md").write_text(
        f"<sub>Generated from [`docs/`](https://github.com/{a.repo}/tree/{ref_q}/docs). "
        "Edits made here are overwritten on the next push — change the repo instead.</sub>\n",
        encoding="utf-8",
    )
    print(f"{len(sources)} pages -> {a.out}")


if __name__ == "__main__":
    main()
