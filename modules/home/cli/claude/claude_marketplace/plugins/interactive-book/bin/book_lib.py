"""Assemble a book's chapter files into one HTML page."""
import html
import re
from pathlib import Path

PLUGIN_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SHELL = PLUGIN_ROOT / "assets" / "shell.html"
DEFAULT_COMPONENTS = PLUGIN_ROOT / "assets" / "components"
REQUIRED_KEYS = ("title", "language", "type", "url")
CHAPTER_RE = re.compile(r"^(\d+)-.*\.html$")
H1_RE = re.compile(r"<h1[^>]*>(.*?)</h1>", re.S | re.I)
TAG_RE = re.compile(r"<[^>]+>")


def read_book_meta(path):
    text = Path(path).read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise ValueError(f"{path}: missing front matter")
    meta = {}
    for line in lines[1:]:
        if line.strip() == "---":
            break
        key, sep, value = line.partition(":")
        if sep:
            meta[key.strip()] = value.strip().strip("\"'")
    else:
        raise ValueError(f"{path}: unterminated front matter")
    for key in REQUIRED_KEYS:
        if not meta.get(key):
            raise ValueError(f"{path}: front matter is missing '{key}'")
    return {key: meta[key] for key in REQUIRED_KEYS}


def chapter_files(book_dir):
    chapters_dir = Path(book_dir) / "chapters"
    if not chapters_dir.is_dir():
        return []
    found = []
    for p in chapters_dir.iterdir():
        m = CHAPTER_RE.match(p.name)
        if m and p.is_file():
            found.append((int(m.group(1)), p.name, p))
    return [p for _, _, p in sorted(found)]


def _label(body, fallback):
    m = H1_RE.search(body)
    if not m:
        return fallback
    return html.unescape(TAG_RE.sub("", m.group(1))).strip() or fallback


def build(book_dir, shell_path=None, components_dir=None):
    book_dir = Path(book_dir)
    meta = read_book_meta(book_dir / "BOOK.md")
    shell = Path(shell_path or DEFAULT_SHELL).read_text(encoding="utf-8")
    comp_dir = Path(components_dir or DEFAULT_COMPONENTS)

    toc, chapters = [], []
    for p in chapter_files(book_dir):
        n = int(CHAPTER_RE.match(p.name).group(1))
        body = p.read_text(encoding="utf-8")
        label = html.escape(_label(body, p.stem))
        toc.append(f'<li><a href="#cap-{n}">{label}</a></li>')
        chapters.append(f'<section class="chapter" id="cap-{n}">\n{body}\n</section>')

    scripts = sorted(comp_dir.glob("*.js")) if comp_dir.is_dir() else []
    components = ""
    if scripts:
        code = "\n".join(s.read_text(encoding="utf-8") for s in scripts)
        components = "<script>\n" + code.replace("</script", "<\\/script") + "\n</script>"

    values = {
        "TITLE": html.escape(meta["title"]),
        "LANG": html.escape(meta["language"], quote=True),
        "TOC": "<ol>" + "".join(toc) + "</ol>" if toc else "",
        "CHAPTERS": "\n".join(chapters),
        "COMPONENTS": components,
    }
    # single pass so chapter text containing a placeholder is never re-expanded
    return re.sub(r"\{\{(TITLE|LANG|TOC|CHAPTERS|COMPONENTS)\}\}",
                  lambda m: values[m.group(1)], shell)
