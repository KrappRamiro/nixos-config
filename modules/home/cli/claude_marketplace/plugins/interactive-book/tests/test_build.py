import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PLUGIN / "bin"))

from book_lib import build, chapter_files, read_book_meta  # noqa: E402

SHELL = (
    "<!doctype html><html lang=\"{{LANG}}\"><head><title>{{TITLE}}</title></head>"
    "<body><nav>{{TOC}}</nav><main>{{CHAPTERS}}</main>{{COMPONENTS}}</body></html>"
)
BOOK_MD = "---\ntitle: Sample Book\nlanguage: en\ntype: guide\nurl: https://example.com/b\n---\n\nBody\n"


def make_book(root, md=BOOK_MD, chapters=()):
    root = Path(root)
    root.mkdir(parents=True, exist_ok=True)
    (root / "BOOK.md").write_text(md)
    if chapters:
        (root / "chapters").mkdir()
    for name, h1 in chapters:
        (root / "chapters" / name).write_text(f"<h1>{h1}</h1><p>text</p>")
    return root


class BuildTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)
        self.shell = self.tmp / "shell.html"
        self.shell.write_text(SHELL)

    def test_chapters_sort_numerically(self):
        book = make_book(
            self.tmp / "b",
            chapters=[("10-c.html", "C"), ("02-a.html", "A"), ("09-b.html", "B")],
        )
        self.assertEqual(
            [p.name for p in chapter_files(book)],
            ["02-a.html", "09-b.html", "10-c.html"],
        )

    def test_chapters_outside_chapters_dir_are_ignored(self):
        book = make_book(self.tmp / "b", chapters=[("01-a.html", "A")])
        (book / "02-stray.html").write_text("<h1>Stray</h1>")
        self.assertEqual([p.name for p in chapter_files(book)], ["01-a.html"])

    def test_chapter_gets_anchor_and_toc_entry(self):
        book = make_book(self.tmp / "b", chapters=[("04-x.html", "Fourth")])
        html = build(book, shell_path=self.shell)
        self.assertIn('id="cap-4"', html)
        self.assertIn('href="#cap-4"', html)
        self.assertIn("Fourth", html)

    def test_book_with_no_chapters_builds_cover(self):
        book = make_book(self.tmp / "e")
        self.assertIn("<title>Sample Book</title>", build(book, shell_path=self.shell))

    def test_missing_front_matter_key_fails(self):
        bad = self.tmp / "BOOK.md"
        bad.write_text("---\ntitle: T\ntype: guide\nurl: u\n---\n")
        with self.assertRaisesRegex(ValueError, "language"):
            read_book_meta(bad)

    def test_components_inlined_sorted(self):
        comp = self.tmp / "components"
        comp.mkdir()
        (comp / "b.js").write_text("// B")
        (comp / "a.js").write_text("// A")
        book = make_book(self.tmp / "b")
        html = build(book, shell_path=self.shell, components_dir=comp)
        self.assertEqual(html.count("<script>"), 1)
        self.assertLess(html.index("// A"), html.index("// B"))

    def test_cli_writes_dist(self):
        book = make_book(self.tmp / "b", chapters=[("01-a.html", "A")])
        r = subprocess.run(
            [str(PLUGIN / "bin" / "book-build"), str(book), "--shell", str(self.shell)],
            capture_output=True, text=True,
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('id="cap-1"', (book / "dist" / "book.html").read_text())


if __name__ == "__main__":
    unittest.main()
