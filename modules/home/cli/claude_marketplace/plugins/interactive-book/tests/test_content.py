"""Checks on the skills and the reviewer agent, the instructions every book follows."""
import importlib.machinery
import importlib.util
import re
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent
SKILLS = ("book-voice", "book-exercises", "book-page", "book-interactives")
FRONT_MATTER_FILES = [PLUGIN / "skills" / s / "SKILL.md" for s in SKILLS] + [
    PLUGIN / "agents" / "book-reviewer.md"
]
PASSAGES = PLUGIN / "skills" / "book-voice" / "references" / "passages.md"
ALL_FILES = FRONT_MATTER_FILES + [PASSAGES]
EM_DASH = "\u2014"


def load_lint():
    path = str(PLUGIN / "bin" / "book-lint")
    loader = importlib.machinery.SourceFileLoader("book_lint", path)
    spec = importlib.util.spec_from_loader("book_lint", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod.lint


def read(path):
    return path.read_text(encoding="utf-8")


def flat(text):
    """Collapse line wrapping and blockquote markers so quotes match across lines."""
    return " ".join(re.sub(r"^> ?", "", text, flags=re.M).split())


def front_matter(path):
    lines = read(path).splitlines()
    assert lines[0] == "---", f"{path}: no front matter"
    end = lines.index("---", 1)
    return dict(line.split(": ", 1) for line in lines[1:end] if ": " in line)


def html_blocks(path):
    return re.findall(r"```html\n(.*?)```", read(path), re.S)


class ContentTests(unittest.TestCase):
    def test_every_file_has_name_and_description(self):
        for path in FRONT_MATTER_FILES:
            meta = front_matter(path)
            self.assertTrue(meta.get("name"), path)
            self.assertTrue(meta.get("description"), path)

    def test_names_match_the_interfaces(self):
        for skill in SKILLS:
            path = PLUGIN / "skills" / skill / "SKILL.md"
            self.assertEqual(front_matter(path)["name"], skill)
        self.assertEqual(front_matter(FRONT_MATTER_FILES[-1])["name"], "book-reviewer")

    def test_skill_descriptions_say_when_to_use(self):
        for path in FRONT_MATTER_FILES[:-1]:
            self.assertIn("Use when", front_matter(path)["description"], path)

    def test_no_em_dashes(self):
        for path in ALL_FILES:
            self.assertNotIn(EM_DASH, read(path), path)

    def test_no_private_identifiers(self):
        for path in ALL_FILES:
            text = read(path).lower()
            self.assertNotIn("scratchpad", text, path)

    def test_passages_hold_the_chosen_chapter_8_passage(self):
        self.assertIn(
            "so much so that we call this activity component-based thinking. "
            "Component-based thinking is seeing the structure of a system",
            flat(read(PASSAGES)),
        )

    def test_passages_hold_the_approved_calibration_sample(self):
        self.assertIn(
            "A calibration is a way of seeing a raw reading as a position "
            "between two known points",
            flat(read(PASSAGES)),
        )

    def test_voice_says_counts_are_never_a_target(self):
        self.assertIn("never a target", flat(read(FRONT_MATTER_FILES[0])))

    def test_voice_leads_with_how_sentences_join(self):
        text = read(FRONT_MATTER_FILES[0])
        body = text.split("---", 2)[2]
        first_heading = re.search(r"^## (.+)$", body, re.M).group(1)
        self.assertIn("join", first_heading.lower())

    def test_no_numeric_size_targets(self):
        pattern = re.compile(r"\b\d+\s*(?:-|to)?\s*\d*\s*(?:words|sentences|paragraphs)\b", re.I)
        for path in FRONT_MATTER_FILES:
            self.assertIsNone(pattern.search(read(path)), path)

    def test_reviewer_tools_and_finding_shape(self):
        path = FRONT_MATTER_FILES[-1]
        self.assertEqual(front_matter(path)["tools"], "Read, Grep, Bash")
        text = read(path)
        for field in ("category", "quote", "why", "fix"):
            self.assertIn(f'"{field}"', text)
        self.assertIn("Hechos", text)

    def test_readers_materials_rule_reaches_every_step(self):
        for path in (
            PLUGIN / "skills" / "book-page" / "SKILL.md",
            PLUGIN / "skills" / "book-voice" / "SKILL.md",
            PLUGIN / "commands" / "book-new.md",
            PLUGIN / "commands" / "book-chapter.md",
            PLUGIN / "agents" / "book-reviewer.md",
        ):
            self.assertIn("eader's materials", read(path), path)
        self.assertIn("`unexplained-reference`", read(PLUGIN / "agents" / "book-reviewer.md"))

    def test_page_states_the_publish_rules(self):
        text = flat(read(PLUGIN / "skills" / "book-page" / "SKILL.md"))
        self.assertIn("Hechos", text)
        self.assertIn('{"comments": {"composer_only": true}, "sample": {}, "db": {}, "user": {}}', text)
        self.assertIn("read", text)
        self.assertIn("url", text)

    def test_page_puts_chapters_in_their_directory(self):
        self.assertIn("chapters/", read(PLUGIN / "skills" / "book-page" / "SKILL.md"))

    def test_interactives_name_every_highlighted_language(self):
        text = read(PLUGIN / "skills" / "book-interactives" / "SKILL.md")
        for lang in ("bash", "c", "cpp", "go", "json", "nix", "python", "toml",
                     "typescript", "yaml", "sql"):
            self.assertIn(f"`{lang}`", text)

    def test_interactives_offer_native_mermaid(self):
        self.assertIn('<pre class="mermaid">', read(PLUGIN / "skills" / "book-interactives" / "SKILL.md"))

    def test_page_defines_the_verification_record(self):
        text = read(PLUGIN / "skills" / "book-page" / "SKILL.md")
        self.assertIn("verification/NN.md", text)
        self.assertRegex(text, r"verification/\s+# ")
        for status in ("ran", "compiled", "failed"):
            self.assertIn(f"`{status}`", text)

    def test_reviewer_checks_the_chapter_against_the_record(self):
        text = flat(read(FRONT_MATTER_FILES[-1]))
        self.assertIn("verification/NN.md", text.split("## What to check")[0])
        check = text.split("`unverified-claim`:")[1].split("Never report")[0]
        self.assertIn("absent from the record", check)
        self.assertIn("failed", check)
        self.assertIn("blocking", check.lower())

    def test_opening_quote_is_optional_and_recorded(self):
        voice = flat(read(FRONT_MATTER_FILES[0]))
        page = flat(read(PLUGIN / "skills" / "book-page" / "SKILL.md"))
        for text in (voice, page):
            self.assertIn("No verified quote means no quote", text)
        self.assertIn("## Opening quote", read(PLUGIN / "skills" / "book-page" / "SKILL.md"))
        reviewer = flat(read(FRONT_MATTER_FILES[-1]))
        self.assertRegex(reviewer, r"opening quote absent from the record.{0,120}blocking finding")

    def test_voice_rules_judge_the_single_passage(self):
        for path in (FRONT_MATTER_FILES[0], FRONT_MATTER_FILES[-1]):
            text = flat(read(path))
            self.assertNotIn("mannerism", text, path)
            self.assertIn("does no work in its sentence", text, path)

    def test_voice_keeps_one_idea_per_paragraph(self):
        voice = flat(read(FRONT_MATTER_FILES[0]))
        self.assertIn("One idea per paragraph", voice)
        self.assertIn("show the code before explaining it", voice)
        reviewer = flat(read(FRONT_MATTER_FILES[-1]))
        self.assertIn("stacks several ideas", reviewer)

    def test_memory_passages_get_a_figure(self):
        interactives = read(PLUGIN / "skills" / "book-interactives" / "SKILL.md")
        self.assertIn("### Memory diagrams", interactives)
        self.assertIn("draw it next to the prose", flat(read(FRONT_MATTER_FILES[0])))
        self.assertIn("`missing-figure`", read(FRONT_MATTER_FILES[-1]))

    def test_voice_makes_no_claim_that_the_rewrite_adds_nothing(self):
        self.assertNotIn("adds no facts", flat(read(FRONT_MATTER_FILES[0])))

    def test_page_accepts_git_history_for_anecdotes(self):
        self.assertIn("Hechos or git history", flat(read(PLUGIN / "skills" / "book-page" / "SKILL.md")))

    def test_page_says_language_key_must_be_present(self):
        self.assertIn("The key must be present", flat(read(PLUGIN / "skills" / "book-page" / "SKILL.md")))

    def test_interactives_do_not_offer_reading_the_artifact_as_a_check(self):
        text = flat(read(PLUGIN / "skills" / "book-interactives" / "SKILL.md"))
        self.assertNotIn("read the live artifact", text)
        self.assertIn("not exercised", text)

    def test_every_example_figure_has_its_anchor(self):
        for block in html_blocks(PLUGIN / "skills" / "book-interactives" / "SKILL.md"):
            for n in re.findall(r"<figcaption>Figure (\d+-\d+)\.", block):
                self.assertIn(f'id="fig-{n}"', block)

    def test_exercise_example_passes_lint(self):
        lint = load_lint()
        blocks = html_blocks(PLUGIN / "skills" / "book-exercises" / "SKILL.md")
        self.assertTrue(blocks)
        for block in blocks:
            self.assertEqual(lint(block), [])

    def test_interactive_examples_cover_each_component_and_pass_lint(self):
        lint = load_lint()
        blocks = html_blocks(PLUGIN / "skills" / "book-interactives" / "SKILL.md")
        joined = "\n".join(blocks)
        for call in ("Book.slider(", "Book.stepper(", "Book.tabs("):
            self.assertIn(call, joined)
        for block in blocks:
            self.assertEqual(lint(block), [])


if __name__ == "__main__":
    unittest.main()
