import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
HOOK = PLUGIN / "bin" / "book-lint-hook"


def run_raw(text):
    return subprocess.run(["python3", str(HOOK)], input=text, capture_output=True, text=True)


def run(tool_name="Artifact", **tool_input):
    return run_raw(json.dumps({"tool_name": tool_name, "tool_input": tool_input}))


class HookTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def page(self, rel, html):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(html, encoding="utf-8")
        return str(p)

    def test_blocks_dirty_book(self):
        p = self.page("book/dist/index.html", "<p>bad \u2014 dash</p>")
        r = run(file_path=p)
        self.assertEqual(r.returncode, 2)
        self.assertIn("em-dash", r.stderr)

    def test_allows_clean_book(self):
        p = self.page("book/dist/index.html", "<p>fine</p>")
        self.assertEqual(run(file_path=p).returncode, 0)

    def test_ignores_other_artifacts(self):
        self.assertEqual(run(file_path="/tmp/page.html").returncode, 0)

    def test_ignores_lookalike_dir(self):
        p = self.page("mybook/dist/index.html", "<p>bad \u2014 dash</p>")
        self.assertEqual(run(file_path=p).returncode, 0)

    def test_ignores_call_without_file_path(self):
        self.assertEqual(run(action="list").returncode, 0)

    def test_ignores_other_tools(self):
        p = self.page("book/dist/index.html", "<p>bad \u2014 dash</p>")
        self.assertEqual(run(tool_name="Write", file_path=p).returncode, 0)

    def test_edits_introducing_lint_failure_block(self):
        p = self.page("book/dist/index.html", "<p>fine</p>")
        r = run(file_path=p, edits=[{"old_str": "fine", "new_str": "bad \u2014 dash"}])
        self.assertEqual(r.returncode, 2)

    def test_edits_fixing_dirty_book_allow(self):
        p = self.page("book/dist/index.html", "<p>bad \u2014 dash</p>")
        r = run(file_path=p, edits=[{"old_str": " \u2014 dash", "new_str": " dash"}])
        self.assertEqual(r.returncode, 0)

    def test_edits_that_do_not_apply_fail_open(self):
        p = self.page("book/dist/index.html", "<p>bad \u2014 dash</p>")
        r = run(file_path=p, edits=[{"old_str": "absent", "new_str": "x"}])
        self.assertEqual(r.returncode, 0)

    def test_lint_crash_blocks(self):
        p = self.page("book/dist/index.html", "<p>fine</p>")
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        hook = bin_dir / "book-lint-hook"
        shutil.copy(HOOK, hook)
        (bin_dir / "book-lint").write_text("def lint(html):\n    raise RuntimeError('boom')\n")
        event = json.dumps({"tool_name": "Artifact", "tool_input": {"file_path": p}})
        r = subprocess.run(["python3", str(hook)], input=event, capture_output=True, text=True)
        self.assertEqual(r.returncode, 2)
        self.assertIn("boom", r.stderr)

    def test_missing_file_fails_open(self):
        self.assertEqual(run(file_path=str(self.root / "book/dist/absent.html")).returncode, 0)

    def test_ignores_malformed_stdin(self):
        self.assertEqual(run_raw("not json").returncode, 0)


if __name__ == "__main__":
    unittest.main()
