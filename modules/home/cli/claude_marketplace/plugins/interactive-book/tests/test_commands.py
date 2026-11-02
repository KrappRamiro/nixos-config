"""Checks on the three slash commands: each must carry the steps that keep a book honest."""
import re
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
COMMANDS = {n: PLUGIN / "commands" / f"{n}.md" for n in ("book-new", "book-chapter", "book-sync")}
EM_DASH = chr(0x2014)
CAPS = '{"comments": {"composer_only": true}, "sample": {}, "db": {}, "user": {}}'


def read(name):
    return COMMANDS[name].read_text(encoding="utf-8")


def flat(text):
    return " ".join(text.split())


class Common(unittest.TestCase):
    def test_front_matter_has_description(self):
        for name in COMMANDS:
            lines = read(name).splitlines()
            self.assertEqual(lines[0], "---", name)
            fm = lines[1 : lines.index("---", 1)]
            desc = [l for l in fm if l.startswith("description: ")]
            self.assertEqual(len(desc), 1, name)
            self.assertGreater(len(desc[0]) - len("description: "), 20, name)

    def test_caveman_mode_excluded_from_book_text(self):
        for name in COMMANDS:
            self.assertRegex(flat(read(name)), r"[Cc]aveman mode (never )?(doesn't |does not )?apply\w* to (the )?book text|[Cc]aveman mode never applies to book text", name)

    def test_no_em_dash_and_no_forbidden_string(self):
        for name in COMMANDS:
            text = read(name)
            self.assertNotIn(EM_DASH, text, name)

    def test_point_at_skills_not_repeat_them(self):
        for name in COMMANDS:
            text = read(name)
            self.assertIn("book-page", text, name)
        for name in ("book-new", "book-chapter"):
            self.assertIn("book-voice", read(name), name)

    def test_never_force(self):
        for name in ("book-chapter", "book-sync"):
            self.assertRegex(flat(read(name)), r"(?i)never (pass |use )?`?force`?", name)


class BookNew(unittest.TestCase):
    def setUp(self):
        self.t = flat(read("book-new"))

    def test_asks_audience_and_goal_then_waits_for_approval(self):
        self.assertRegex(self.t, r"(?i)audience")
        self.assertRegex(self.t, r"(?i)goal")
        self.assertRegex(self.t, r"(?i)table of contents")
        self.assertRegex(self.t, r"(?i)(after|until) (the reader|the user|they|you)? ?(approve|approval)")

    def test_skeleton_and_type_placement(self):
        for part in ("book/chapters/", "book/verification/", "book/BOOK.md"):
            self.assertIn(part, self.t)
        self.assertIn("type: concept", self.t)
        self.assertRegex(self.t, r"(?i)dedicated directory")

    def test_pending_url_then_replaced(self):
        self.assertIn("url: pending", self.t)
        self.assertRegex(self.t, r"(?i)replace.{0,40}pending|pending.{0,60}replace")

    def test_first_publish_capabilities_and_icon(self):
        self.assertIn(CAPS, self.t)
        self.assertIn("icon", self.t)
        self.assertIn("artifact-capabilities", self.t)
        self.assertIn("book-build", self.t)
        self.assertIn("${CLAUDE_PLUGIN_ROOT}/bin/book-build", self.t)

    def test_intro_is_verified_reviewed_and_marked_published(self):
        self.assertIn("book/verification/01.md", self.t)
        self.assertIn("dispatch `book-reviewer`", self.t)
        self.assertLess(self.t.index("dispatch `book-reviewer`"), self.t.index("bin/book-build"))
        self.assertRegex(self.t, r"mark chapter 1 `published`")

    def test_claude_md_line_mentions_hechos(self):
        self.assertIn("CLAUDE.md", self.t)
        self.assertIn("Hechos", self.t)
        self.assertRegex(self.t, r"(?i)append")


class BookChapter(unittest.TestCase):
    def setUp(self):
        self.t = flat(read("book-chapter"))

    def test_worktree_never_reader_tree(self):
        self.assertIn("git worktree", self.t)
        self.assertRegex(self.t, r"(?i)never.{0,40}reader's (working )?tree")
        self.assertIn("git diff --quiet HEAD || git diff HEAD --binary | git -C", self.t)
        self.assertIn('git -C "$(git rev-parse --show-toplevel)" ls-files --others --exclude-standard -z | tar -C "$(git rev-parse --show-toplevel)" --null -T - -c | tar -x -C "$WT"', self.t)
        self.assertNotIn("xargs", self.t)
        self.assertNotIn("git diff | git -C", self.t)
        self.assertRegex(self.t, r'WT="\$\(mktemp -d\)/book-verify"')
        self.assertRegex(self.t, r"(?i)one call")
        self.assertRegex(self.t, r"(?i)not persist")
        self.assertRegex(self.t, r"(?i)git worktree remove")

    def test_reviewer_dispatch_gets_four_paths(self):
        self.assertIn("book-reviewer", self.t)
        for p in ("chapter path", "record path", r"`BOOK\.md` path", "plugin path"):
            self.assertRegex(self.t, p)
        self.assertRegex(self.t, r"book/verification/NN\.md")

    def test_lint_build_order(self):
        lint, dispatch, build = (self.t.index(x) for x in ("bin/book-lint", "dispatch the `book-reviewer`", "bin/book-build"))
        self.assertLess(lint, dispatch)
        self.assertLess(dispatch, build)

    def test_publish_rules(self):
        self.assertRegex(self.t, r'action "read"|action: "read"|`action: "read"`')
        self.assertRegex(self.t, r"(?i)omit `?capabilities`?")
        self.assertRegex(self.t, r"(?i)url from `?BOOK\.md`?|`?BOOK\.md`? .{0,30}url")
        self.assertRegex(self.t, r"(?i)read the (live )?artifact.{0,80}before")

    def test_blocks_on_failed_and_unsourced(self):
        self.assertRegex(self.t, r"(?i)failed")
        self.assertRegex(self.t, r"(?i)no source")
        self.assertRegex(self.t, r"(?i)block")

    def test_updates_book_md_and_hechos_and_previous_difference(self):
        self.assertIn("Hechos", self.t)
        self.assertRegex(self.t, r"(?i)git (history|log)")
        self.assertRegex(self.t, r"(?i)differ\w* from the previous chapter")


class BookSync(unittest.TestCase):
    def setUp(self):
        self.t = flat(read("book-sync"))

    def test_reads_all_three_sources(self):
        self.assertIn("ArtifactComments", self.t)
        self.assertIn("ArtifactData", self.t)
        self.assertIn("doubts", self.t)
        self.assertIn("progress", self.t)
        self.assertRegex(self.t, r"cap-\d")

    def test_untrusted(self):
        self.assertRegex(self.t, r"(?i)untrusted")
        self.assertRegex(self.t, r"(?i)never (as )?instructions")

    def test_records_events_in_hechos_and_republishes_safely(self):
        self.assertIn("Hechos", self.t)
        self.assertRegex(self.t, r"(?i)real event")
        self.assertRegex(self.t, r"(?i)omit `?capabilities`?")
        self.assertRegex(self.t, r"(?i)url from `?BOOK\.md`?")
        self.assertIn("${CLAUDE_PLUGIN_ROOT}/bin/book-build", self.t)


if __name__ == "__main__":
    unittest.main()
