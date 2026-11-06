---
description: Start a new interactive book on a topic. Asks about audience and goal, proposes a table of contents, and after approval creates book/, BOOK.md, and the published artifact.
argument-hint: <topic>
---

# /book-new

Start a book on `$ARGUMENTS`. Load the `book-page` and `book-voice` skills first, because `book-page` defines the files, `BOOK.md`, and the publish steps this command follows, and `book-voice` governs the introduction it writes. Caveman mode never applies to book text.

## 1. Ask before writing

If no topic was given, ask for one. Then ask, one question at a time:

1. Who is the audience, and what do they already know?
2. What is the goal: what should the reader be able to do after the last chapter?
3. Is the book `type: code` (it follows a project, and the reader writes code) or `type: concept` (no project, verification is primary sources)?
4. Which language? The default is English, and it is set per book by `language:` in `BOOK.md`.
5. Which documents will the reader read next to the book? Any plan, spec, or notes the book follows that the reader won't read are the author's sources, and chapters must carry their content.

For a `code` book, read the project the book follows (its README, `CLAUDE.md`, and source) so the contents match what the reader is really building.

## 2. Propose, then wait

Propose a table of contents: numbered chapters, one line each saying what the reader can do afterward, in the order a beginner needs them. Write nothing to disk until the user approves it. Revise until they do.

## 3. Create the skeleton

After the user approves the table of contents:

- A `code` book keeps `book/` in the project. A `concept` book keeps it in a dedicated directory, so ask where, or propose one named after the topic, and create it there.
- Create `book/chapters/`, `book/verification/`, and `book/BOOK.md`. Fill `BOOK.md` as `book-page` describes: `title`, `language`, and `type`, then `url: pending`, the subject, the audience and reader level, the reader's materials, the chapter list with every chapter marked `draft`, and empty "Facts already taught", "Decisions", and "Hechos" sections.
- The shell builds the cover and the index from `BOOK.md` and the chapters. Write the introduction as `book/chapters/01-slug.html`, following `book-voice`. Chapter numbers stay stable from here on.
- Add a line to the `CLAUDE.md` of the project (or of the dedicated directory) that tells every session: this project has a book at `book/BOOK.md`, read it before teaching, and append real teaching errors, surprises, and decisions to its "Hechos" section with a date and a source.

## 4. Verify, review, build, publish

The introduction goes through the same checks as every chapter. Read `${CLAUDE_PLUGIN_ROOT}/commands/book-chapter.md`, then follow its steps 3 and 5: write `book/verification/01.md` (a chapter with no code and no claims still gets a record that says so), verify in a throwaway `git worktree` if it has code, lint, and dispatch `book-reviewer` with the chapter path, record path, `BOOK.md` path, and plugin path. Fix its findings first.

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-lint" book/chapters/01-slug.html
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-build" book
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-lint" book/dist/book.html
```

Fix findings in the chapter source and rebuild. Then publish from `book/dist/book.html`: load the `artifact-capabilities` skill, call Artifact with an `icon`, a one-sentence `description`, and these capabilities exactly:

```json
{"comments": {"composer_only": true}, "sample": {}, "db": {}, "user": {}}
```

Right after the publish, replace `url: pending` in `BOOK.md` with the returned URL, and mark chapter 1 `published` in the chapter list, so that `/book-chapter` does not rewrite it. Every later publish takes that URL from `BOOK.md` (see `book-page`).

Report the URL and the chapter list, and say that `/book-chapter` writes the next chapter.
