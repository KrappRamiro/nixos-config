# Interactive Book Plugin Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship an `interactive-book` Claude Code plugin, installed declaratively from this repo, that creates and extends book Artifacts across sessions.

**Architecture:** A local marketplace directory holds one plugin. Commands orchestrate, skills hold the rules, `book-reviewer` reviews independently, and two Python scripts build the page and block bad prose through a `PreToolUse` hook. Each book's source lives in `book/` beside its work.

**Tech Stack:** Nix Home Manager, Claude Code plugin format, Python 3 standard library (`unittest`), vanilla JS, Prism, marked, DOMPurify.

**Spec:** `docs/superpowers/specs/2026-11-01-interactive-book-plugin-design.md`. Source pages: `docs/superpowers/specs/2026-11-01-interactive-book-spike.html` (approved working page) and `2026-11-01-interactive-book-mockups.html`.

## Global Constraints

- This repo is meant to become public: no work identifiers, client names, or project paths. Before each commit, run `git config user.email` and grep the staged diff for the identifiers in any `~/.claude/rules/*-local.md`.
- No em dashes in any file. Word counts are never a target or a check.
- Default book language is English, set per book by `language:` in `BOOK.md`.
- All books share the lab manual look in `shell.html`, light and dark.
- Exercises are always solved. The parts are problem, thinking, optional attempt, solution, verify, improve.
- Anecdotes must have happened. Caveman mode never applies to book text.
- Code that doesn't compile, and claims with no source, block publishing. Code that compiles but can't run in the session publishes with a visible note.
- Scripts use only the Python standard library and `python3` from `PATH`.
- Script URLs load from cdnjs at exact versions: prism 1.29.0, marked 12.0.2, dompurify 3.1.6.
- Flakes only see tracked files, so `git add` new plugin files before any Nix build.
- Work on branch `feat/interactive-book`.

## Review Focus

- A capability resolves to `null` (signed out, consent denied): the book stays readable and the affordance hides. Test in Task 3.
- Chapter 10 exists alongside chapter 9: chapters sort numerically, so 10 follows 9. Test in Task 2.
- The hook sees an `Artifact` call for a file outside `book/dist/`, or a call with no `file_path`: it allows it silently. Test in Task 5.
- An "ask the book" answer contains raw HTML such as `<img onerror=...>`: it never executes. Test in Task 3.
- A book with no chapters yet: `book-build` still produces a valid cover and index. Test in Task 2.

---

### Task 1: Marketplace wired into Home Manager

**Files:**
- Create: `modules/home/cli/claude_marketplace/.claude-plugin/marketplace.json`
- Create: `modules/home/cli/claude_marketplace/plugins/interactive-book/.claude-plugin/plugin.json`
- Modify: `modules/home/cli/claude.nix` (`marketplaces` near line 400, always-on plugin list near line 29)
- Modify: `modules/home/cli/claude_code_skills/skill-selection-guide.md`

**Interfaces:**
- Produces: plugin ID `interactive-book@krapp-plugins-nix`; plugin root `modules/home/cli/claude_marketplace/plugins/interactive-book/`, called `PLUGIN` below.

- [ ] **Step 1: Write both JSON manifests**

`marketplace.json`: `name` is `krapp-plugins`, `owner.name` is `Ramiro Krapp`, and one `plugins` entry with `name: interactive-book`, `source: ./plugins/interactive-book`, and a one-line `description`. `plugin.json`: `name`, `description`, `version: 0.1.0`.

- [ ] **Step 2: Register the marketplace**

Add `krapp-plugins-nix = ./claude_marketplace;` to `marketplaces`, and `"interactive-book@krapp-plugins-nix"` to the always-on list.

- [ ] **Step 3: Add the plugin to the selection guide**

One entry saying when it applies: the user wants a book, or a `book/BOOK.md` exists.

- [ ] **Step 4: Evaluate the config**

Run: `git add modules/home/cli/claude_marketplace && nix eval --impure .#homeConfigurations.krapp.activationPackage.drvPath`
Expected: prints a `.drv` path with no evaluation error.

- [ ] **Step 5: Commit**

`git commit -m "feat(claude): add local marketplace with interactive-book plugin"`

### Task 2: `book-build`

**Files:**
- Create: `PLUGIN/bin/book-build`, `PLUGIN/bin/book_lib.py`
- Test: `PLUGIN/tests/test_build.py`

**Interfaces:**
- Consumes: `PLUGIN/assets/shell.html` with placeholders `{{TITLE}}`, `{{LANG}}`, `{{TOC}}`, `{{CHAPTERS}}`, `{{COMPONENTS}}`. Tests use a fixture shell, and Task 3 supplies the real one.
- Produces: `book-build <book-dir>` writing `<book-dir>/dist/book.html`; `read_book_meta(path) -> dict` with keys `title`, `language`, `type`, `url` from the front matter of `BOOK.md`; `chapter_files(book_dir) -> list[Path]`.

- [ ] **Step 1: Write the failing tests**

```python
def test_chapters_sort_numerically(self):  # 02, 09, 10 stay in that order
    self.assertEqual([p.name for p in chapter_files(book)], ["02-a.html", "09-b.html", "10-c.html"])

def test_chapter_gets_anchor_and_toc_entry(self):
    html = build(book)
    self.assertIn('id="cap-4"', html)
    self.assertIn('href="#cap-4"', html)

def test_book_with_no_chapters_builds_cover(self):
    self.assertIn("<title>Sample Book</title>", build(empty_book))

def test_missing_front_matter_key_fails(self):
    with self.assertRaisesRegex(ValueError, "language"):
        read_book_meta(bad_book_md)
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest discover -s PLUGIN/tests`
Expected: FAIL with `ModuleNotFoundError: book_lib`.

- [ ] **Step 3: Implement `book_lib.py` and `bin/book-build`**

The chapter number comes from the filename prefix, and the TOC label from the chapter's `<h1>`. `{{COMPONENTS}}` receives every `assets/components/*.js`, sorted, inside one inline `<script>`. Locate assets relative to `__file__`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m unittest discover -s PLUGIN/tests`
Expected: all pass.

- [ ] **Step 5: Commit**

`git commit -m "feat(book): assemble chapters into one page"`

### Task 3: Shell and components

**Files:**
- Create: `PLUGIN/assets/shell.html`
- Create: `PLUGIN/assets/components/{00-core,ask,comments,progress,figures}.js`
- Test: `PLUGIN/tests/test_shell.py`, `PLUGIN/tests/components.test.mjs`

**Interfaces:**
- Consumes: the spike page. Tokens, layout, and code styling move over unchanged.
- Produces: `window.Book.highlightAll(root)`, `Book.renderMarkdown(el, text)`, `Book.slider(el, {min, max, value, rows})` where `rows(value)` returns `[code, liveValue, hot]`, `Book.stepper(el, {steps})`, `Book.tabs(el)`. `db` collections `doubts/<id>` as `{title, createdAt, messages}` and `progress/<chapter>` as `{read: true, at}`. Declared capabilities: `comments` (`composer_only: true`), `sample`, `db`, `user`.

- [ ] **Step 1: Write the failing tests**

`test_shell.py`: the shell contains all five placeholders, the three pinned script URLs, `viewport-fit-sides`, both dark token blocks, and no em dash.

`components.test.mjs`, run with `node --test`, loads each component against a small DOM stub:

```js
test('sanitize runs before insertion', ...)   // renderMarkdown passes marked's output through DOMPurify.sanitize
test('falls back to text without marked', ...) // el.textContent === raw
test('lightUp tolerates null capabilities', ...) // claude.use resolves null: no throw, #ask stays hidden
test('format rules travel on the last turn', ...) // last input message ends with the FORMAT block
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m unittest discover -s PLUGIN/tests && node --test PLUGIN/tests/`
Expected: FAIL, files missing.

- [ ] **Step 3: Implement the shell and components from the spike**

Split the spike's script by responsibility, generalizing Figures 4-1 and 4-2 into `Book.slider` and leaving chapter-specific logic to inline scripts in chapters. Add a "Mark chapter as read" button in `progress.js`. Add `Book.stepper` and `Book.tabs`, which the spike lacks.

- [ ] **Step 4: Run tests to verify they pass**

Expected: all pass.

- [ ] **Step 5: Publish a private test book and check it**

Build a two-chapter fixture and publish it with the Artifact tool. Ask the user to confirm highlighting, Mermaid, tabs, comments, and dark theme, because none of these can be seen from the terminal. Report what was and wasn't confirmed.

- [ ] **Step 6: Commit**

`git commit -m "feat(book): add lab manual shell and interactive components"`

### Task 4: `book-lint`

**Files:**
- Create: `PLUGIN/bin/book-lint`
- Create: `PLUGIN/assets/banned-phrases.txt`
- Test: `PLUGIN/tests/test_lint.py`

**Interfaces:**
- Produces: `book-lint <file.html>` exits 0 when clean and 1 otherwise, printing `<rule>: <context>` per finding; `lint(html: str) -> list[Finding]` with `Finding(rule, context)`. Rule names: `em-dash`, `banned-phrase`, `code-language`, `exercise-shape`, `mostly-bullets`.
- Exercise markup, used by the voice and exercise skills: `<section class="exercise">` containing `data-part` elements `problem`, `thinking`, `solution`, `verify`, `improve`, and optionally `attempt`. `solution`, `verify`, and `improve` sit inside a `<details>`.

- [ ] **Step 1: Write the failing tests**

```python
def test_em_dash_blocks(self): self.assertRule("<p>a \u2014 b</p>", "em-dash")
def test_banned_contrast_english(self): self.assertRule("<p>It's not a bug, it's a feature.</p>", "banned-phrase")
def test_banned_contrast_spanish(self): self.assertRule("<p>No es un bug, es una feature.</p>", "banned-phrase")
def test_code_without_language_blocks(self): self.assertRule("<pre><code>x</code></pre>", "code-language")
def test_exercise_missing_part_blocks(self): self.assertRule(exercise_without("verify"), "exercise-shape")
def test_exercise_without_attempt_passes(self): self.assertEqual(lint(exercise_without("attempt")), [])
def test_section_of_bullets_blocks(self): self.assertRule(section_with_list_only, "mostly-bullets")
def test_long_short_prose_never_flagged(self):  # word counts are not a rule
    self.assertEqual(lint("<p>Short.</p><p>" + "word " * 200 + "</p>"), [])
```

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL, `lint` undefined.

- [ ] **Step 3: Implement `lint(html) -> list[Finding]` with `html.parser`**

`mostly-bullets` flags an `<h2>` section that has lists and no `<p>`. Skip `<pre>` and `<code>` content for phrase rules, and strip the components script before scanning. Banned phrases are regexes, one per line, covering "not X, it's Y", "no es X, es Y", and closing-moral stock phrases.

- [ ] **Step 4: Run tests to verify they pass**

Expected: all pass, and `book-lint` exits 0 on a built fixture.

- [ ] **Step 5: Commit**

`git commit -m "feat(book): add prose and structure lint"`

### Task 5: Blocking hook

**Files:**
- Create: `PLUGIN/hooks/hooks.json`, `PLUGIN/bin/book-lint-hook`
- Test: `PLUGIN/tests/test_hook.py`

**Interfaces:**
- Consumes: `lint` from Task 4.
- Produces: a `PreToolUse` entry with matcher `Artifact` running `python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-lint-hook"`. It reads the event JSON on stdin and exits 2 with findings on stderr to block.

- [ ] **Step 1: Write the failing tests**

```python
def test_blocks_dirty_book(self): self.assertEqual(run(file_path=dirty_dist).returncode, 2)
def test_allows_clean_book(self): self.assertEqual(run(file_path=clean_dist).returncode, 0)
def test_ignores_other_artifacts(self): self.assertEqual(run(file_path="/tmp/page.html").returncode, 0)
def test_ignores_call_without_file_path(self): self.assertEqual(run(action="list").returncode, 0)
def test_ignores_malformed_stdin(self): self.assertEqual(run_raw("not json").returncode, 0)
```

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL, script missing.

- [ ] **Step 3: Implement the hook**

Trigger only when `tool_input.file_path` has path segments `book/dist/`.

- [ ] **Step 4: Run tests to verify they pass, then confirm the mode**

Run: `git add PLUGIN/bin && git update-index --chmod=+x PLUGIN/bin/book-build PLUGIN/bin/book-lint PLUGIN/bin/book-lint-hook`
Expected: all tests pass, and `git ls-files -s PLUGIN/bin` shows mode 100755 for the three scripts.

- [ ] **Step 5: Commit**

`git commit -m "feat(book): block publishing a book that fails lint"`

### Task 6: Skills and reviewer agent

**Files:**
- Create: `PLUGIN/skills/book-voice/SKILL.md`, `PLUGIN/skills/book-voice/references/passages.md`
- Create: `PLUGIN/skills/book-exercises/SKILL.md`
- Create: `PLUGIN/skills/book-page/SKILL.md`
- Create: `PLUGIN/skills/book-interactives/SKILL.md`
- Create: `PLUGIN/agents/book-reviewer.md`
- Test: `PLUGIN/tests/test_content.py`

**Interfaces:**
- Consumes: exercise markup from Task 4, `Book.*` API from Task 3, `book-build` and `book-lint` from Tasks 2 and 4.
- Produces: skill names `book-voice`, `book-exercises`, `book-page`, `book-interactives`; agent `book-reviewer`, returning findings as `{category, quote, why, fix}`.

- [ ] **Step 1: Write the failing tests**

`test_content.py` checks that every skill and agent has `name` and `description` frontmatter, no file contains an em dash, and `passages.md` contains the chosen Chapter 8 passage and the approved calibration sample. `book-voice` must state that counts are never a target.

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL, files missing.

- [ ] **Step 3: Write `book-voice` and `passages.md`**

Move the spec's Voice section and Appendix over. Lead with how sentences join. The epub can supply more passages if it is in `~/Documents`, and the skill notes that path as optional.

- [ ] **Step 4: Write `book-exercises`, `book-page`, and `book-interactives`**

`book-exercises`: the shape, the markup, and the `concept` variant. `book-page`: `BOOK.md` format including `type`, `language`, `url`, and "Hechos", the build and lint steps, read before publish, declared capabilities, and verification notes. `book-interactives`: when each component earns its place, with one working example of each.

- [ ] **Step 5: Write `book-reviewer`**

Tools: Read, Grep, Bash. It reads the chapter and `book-voice`, and has no writing context. It checks AI tells, how sentences join, level jumps, undefined terms, incomplete exercises, invented anecdotes (each must trace to "Hechos" or git history), and unverified claims.

- [ ] **Step 6: Run tests to verify they pass**

Expected: all pass.

- [ ] **Step 7: Commit**

`git commit -m "feat(book): add voice, exercise, page skills and reviewer"`

### Task 7: Commands

**Files:**
- Create: `PLUGIN/commands/book-new.md`, `PLUGIN/commands/book-chapter.md`, `PLUGIN/commands/book-sync.md`
- Test: `PLUGIN/tests/test_commands.py`

**Interfaces:**
- Consumes: all skills, `book-reviewer`, `book-build`, Artifact, ArtifactData, ArtifactComments.

- [ ] **Step 1: Write the failing tests**

Each command has `description` frontmatter. `book-chapter.md` mentions the worktree, `book-reviewer`, `book-lint`, and reading the artifact before publishing. All three state that caveman mode doesn't apply to book text. `book-sync.md` names `doubts`, `progress`, and "Hechos".

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL, files missing.

- [ ] **Step 3: Write the three commands**

`/book-new <topic>`: asks audience and goal, proposes contents, and after approval creates `book/`, `BOOK.md`, a `CLAUDE.md` line that also tells sessions to append to "Hechos", and the artifact with the Task 3 capabilities. `/book-chapter [n]`: follows the spec's steps, verifying solutions in a throwaway `git worktree` and never in the reader's tree. `/book-sync`: reads comments, `doubts`, and `progress` as untrusted data, answers, records events, corrects chapters, and republishes.

- [ ] **Step 4: Run tests to verify they pass**

Expected: all pass.

- [ ] **Step 5: Commit**

`git commit -m "feat(book): add book-new, book-chapter, and book-sync"`

### Task 8: Deploy and verify end to end

**Files:**
- Modify: `CLAUDE.md` (one line on the local marketplace)

- [ ] **Step 1: Document the marketplace and commit**

`git commit -m "docs: note the local Claude marketplace"`

- [ ] **Step 2: Deploy**

The user runs `! just deploy` on a NixOS host, or `! just home-switch` on `ubuntu-gocloud`.
Expected: activation succeeds.

- [ ] **Step 3: Verify in a fresh session**

In an empty temporary git repo, confirm `/book-new` is listed and create a one-chapter test book. Then add an em dash to `book/dist/book.html` and try to publish.
Expected: the hook blocks the publish and names `em-dash`. Delete the test artifact only with the user's confirmation.
