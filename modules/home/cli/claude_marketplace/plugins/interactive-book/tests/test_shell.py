import re
import sys
import tempfile
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
SHELL = PLUGIN / "assets" / "shell.html"
COMPONENTS = PLUGIN / "assets" / "components"
sys.path.insert(0, str(PLUGIN / "bin"))

from book_lib import build  # noqa: E402

CDN = "https://cdnjs.cloudflare.com/ajax/libs/"
SCRIPTS = (
    CDN + "prism/1.29.0/prism.min.js",
    CDN + "marked/12.0.2/marked.min.js",
    CDN + "dompurify/3.1.6/purify.min.js",
)


PRISM_LANGUAGES = ("rust", "bash", "c", "cpp", "go", "json", "nix", "python",
                   "toml", "typescript", "yaml", "sql")


def prism_component(lang):
    return CDN + f"prism/1.29.0/components/prism-{lang}.min.js"


class ShellTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.shell = SHELL.read_text(encoding="utf-8")

    def test_all_placeholders_present(self):
        for name in ("TITLE", "LANG", "TOC", "CHAPTERS", "COMPONENTS"):
            self.assertIn("{{" + name + "}}", self.shell)

    def test_pinned_scripts_present(self):
        for url in SCRIPTS:
            self.assertIn(url, self.shell)

    def test_prism_components_present(self):
        for lang in PRISM_LANGUAGES:
            self.assertIn(prism_component(lang), self.shell)

    def test_prism_components_load_after_their_dependencies(self):
        order = (SCRIPTS[0], prism_component("c"), prism_component("cpp"))
        positions = [self.shell.index(s) for s in order]
        self.assertEqual(positions, sorted(positions))
        self.assertLess(self.shell.index(SCRIPTS[0]), self.shell.index(prism_component("typescript")))
        self.assertLess(self.shell.index(prism_component("sql")), self.shell.index("{{COMPONENTS}}"))

    def test_shell_loads_no_mermaid_script(self):
        self.assertNotRegex(self.shell, r'<script[^>]*mermaid')

    def test_viewport_fit_sides_present(self):
        self.assertIn("viewport-fit-sides", self.shell)

    def test_both_dark_token_blocks_present(self):
        self.assertIn('@media (prefers-color-scheme: dark) { :root:not([data-theme="light"])', self.shell)
        self.assertIn(':root[data-theme="dark"] {', self.shell)

    def test_no_em_dash_in_shell_or_components(self):
        self.assertNotIn("\u2014", self.shell)
        for path in COMPONENTS.glob("*.js"):
            self.assertNotIn("\u2014", path.read_text(encoding="utf-8"), path.name)

    def test_book_is_defined_before_chapter_inline_scripts_run(self):
        positions = [self.shell.index(s) for s in (SCRIPTS[0], "{{COMPONENTS}}", "{{CHAPTERS}}")]
        self.assertEqual(positions, sorted(positions))

    def test_elements_the_components_need_exist(self):
        for element_id in ("ask", "tabs", "thread", "q", "ask-btn", "new-thread"):
            self.assertIn(f'id="{element_id}"', self.shell)
        self.assertRegex(self.shell, r'<section class="ask" id="ask" hidden>')

    def test_follows_the_artifact_page_contract(self):
        self.assertTrue(self.shell.startswith("<title>{{TITLE}}</title>"))
        self.assertIsNone(re.search(r"<!doctype|</?(html|head|body)\b", self.shell, re.I))
        self.assertLess(self.shell.index("</style>"), self.shell.index("<script"))

    def test_language_is_set_by_inline_script(self):
        self.assertIn("document.documentElement.lang = '{{LANG}}'", self.shell)

    def test_no_book_specific_content(self):
        sources = [self.shell] + [p.read_text(encoding="utf-8") for p in COMPONENTS.glob("*.js")]
        for text in sources:
            self.assertIsNone(re.search(r"Humedad|Calibration|Throwaway|2309|dry_mv", text))

    def test_book_without_chapters_builds_a_cover(self):
        with tempfile.TemporaryDirectory() as tmp:
            book = Path(tmp)
            (book / "BOOK.md").write_text("---\ntitle: A & B\nlanguage: es\ntype: code\nurl: u\n---\n")
            page = build(book)
        self.assertIn("document.documentElement.lang = 'es'", page)
        self.assertIn('<h1 class="cover-title">A &amp; B</h1>', page)
        self.assertNotRegex(page, r"\{\{[A-Z]+\}\}")


if __name__ == "__main__":
    unittest.main()
