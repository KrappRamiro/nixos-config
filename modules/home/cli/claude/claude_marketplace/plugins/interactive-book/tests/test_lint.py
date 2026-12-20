import importlib.machinery
import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PLUGIN / "bin"))
LINT = PLUGIN / "bin" / "book-lint"
BUILD = PLUGIN / "bin" / "book-build"


def load_lint():
    loader = importlib.machinery.SourceFileLoader("book_lint", str(LINT))
    spec = importlib.util.spec_from_loader("book_lint", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


lint = load_lint().lint

PARTS = ("problem", "thinking", "attempt", "solution", "verify", "improve")
INSIDE_DETAILS = ("solution", "verify", "improve")


def exercise_without(skip=None):
    out = '<section class="exercise">'
    for part in PARTS:
        if part == skip:
            continue
        el = f'<div data-part="{part}"><p>x</p></div>'
        out += f"<details>{el}</details>" if part in INSIDE_DETAILS else el
    return out + "</section>"


class LintTests(unittest.TestCase):
    def assertRule(self, html, rule):
        self.assertIn(rule, [f.rule for f in lint(html)])

    def test_em_dash_blocks(self):
        self.assertRule("<p>a \u2014 b</p>", "em-dash")

    def test_em_dash_entities_block(self):
        for entity in ("&mdash;", "&#8212;", "&#x2014;", "&#X2014;"):
            self.assertRule(f"<p>a {entity} b</p>", "em-dash")

    def test_near_em_dash_entities_pass(self):
        self.assertEqual(lint("<p>a &ndash; b &#82120; c</p>"), [])

    def test_banned_contrast_english(self):
        self.assertRule("<p>It's not a bug, it's a feature.</p>", "banned-phrase")

    def test_banned_contrast_spanish(self):
        self.assertRule("<p>No es un bug, es una feature.</p>", "banned-phrase")

    def test_banned_phrase_inside_code_ignored(self):
        html = '<pre><code class="language-text">it\'s not a bug, it\'s a feature</code></pre>'
        self.assertEqual(lint(html), [])

    def test_banned_phrase_inside_script_ignored(self):
        self.assertEqual(lint("<script>var s = \"it's not a bug, it's a feature\";</script>"), [])

    def test_code_without_language_blocks(self):
        self.assertRule("<pre><code>x</code></pre>", "code-language")

    def test_code_with_language_passes(self):
        self.assertEqual(lint('<pre><code class="language-rust">x</code></pre>'), [])

    def test_lang_prefix_on_code_blocks(self):
        self.assertRule('<pre><code class="lang-rust">x</code></pre>', "code-language")

    def test_language_on_pre_only_blocks(self):
        self.assertRule('<pre class="language-rust"><code>x</code></pre>', "code-language")

    def test_bare_pre_blocks(self):
        self.assertRule("<pre>fn main() {}</pre>", "code-language")

    def test_unclosed_bare_pre_blocks(self):
        self.assertRule("<pre>fn main() {}", "code-language")
        self.assertRule("<div><pre>fn main() {}</div>", "code-language")

    def test_mermaid_pre_passes(self):
        self.assertEqual(lint('<pre class="mermaid">flowchart LR\n  a --> b</pre>'), [])

    def test_exercise_missing_part_blocks(self):
        self.assertRule(exercise_without("verify"), "exercise-shape")

    def test_exercise_solution_outside_details_blocks(self):
        html = exercise_without("solution").replace(
            "</section>", '<div data-part="solution"><p>x</p></div></section>')
        self.assertRule(html, "exercise-shape")

    def test_exercise_without_attempt_passes(self):
        self.assertEqual(lint(exercise_without("attempt")), [])

    def test_exercise_complete_passes(self):
        self.assertEqual(lint(exercise_without()), [])

    def test_section_of_bullets_blocks(self):
        self.assertRule("<h2>T</h2><ul><li>a</li><li>b</li></ul>", "mostly-bullets")

    def test_section_with_prose_and_list_passes(self):
        self.assertEqual(lint("<h2>T</h2><p>intro</p><ul><li>a</li></ul>"), [])

    def test_long_short_prose_never_flagged(self):
        self.assertEqual(lint("<p>Short.</p><p>" + "word " * 200 + "</p>"), [])


class BuiltPageTests(unittest.TestCase):
    def test_cli_exit_codes_and_built_page_clean(self):
        with tempfile.TemporaryDirectory() as tmp:
            book = Path(tmp) / "book"
            book.mkdir()
            (book / "BOOK.md").write_text(
                "---\ntitle: Sample\nlanguage: en\ntype: guide\nurl: https://example.com/b\n---\n\nBody\n")
            (book / "chapters").mkdir()
            (book / "chapters" / "01-intro.html").write_text(
                '<h1>Intro</h1><h2>Why</h2><p>Plain text.</p>'
                '<pre><code class="language-rust">fn main() {}</code></pre>')
            r = subprocess.run([sys.executable, str(BUILD), str(book)],
                               capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            page = book / "dist" / "book.html"
            r = subprocess.run([str(LINT), str(page)], capture_output=True, text=True)
            self.assertEqual((r.returncode, r.stdout), (0, ""), r.stdout)
            bad = Path(tmp) / "bad.html"
            bad.write_text("<p>a \u2014 b</p>")
            r = subprocess.run([str(LINT), str(bad)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 1)
            self.assertTrue(r.stdout.startswith("em-dash: "))


if __name__ == "__main__":
    unittest.main()
