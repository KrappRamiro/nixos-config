---
description: Write the next chapter (or chapter n) of an interactive book. Verifies code and claims in a throwaway git worktree, lints, has book-reviewer check it, then publishes to the same URL.
argument-hint: [n]
---

# /book-chapter

Write chapter `$ARGUMENTS`, or the first chapter marked `draft` in `BOOK.md` when no number is given. Load `book-page`, `book-voice`, `book-exercises`, and `book-interactives` first, because the rules live there and this command only orders the work. Caveman mode never applies to book text.

## 1. Read

- Read `book/BOOK.md`: language, type, reader level, "Reader's materials", "Facts already taught", "Decisions", and "Hechos".
- When the chapter follows an author's source, such as a plan task or a spec section, put everything the reader needs from it into the chapter: each requirement, constraint, test case, and step. The reader has only the chapter and their "Reader's materials".
- Read the previous chapters you build on.
- For a `code` book, read the code the reader has actually written now, not only the previous chapter's solution. When it differs from the previous chapter's solution, say so in the chapter, in a sentence that names the difference.
- Look for real events to tell: "Hechos", `git log` and `git show` of the project, and the project notes. A chapter with no real anecdote has none.

## 2. Research

Research the topic against primary sources and the project's locked dependency versions. Collect each source as you go, because step 3 records it.

## 3. Verify and record

Write `book/verification/NN.md` while verifying, in the format `book-page` gives, with every code sample, every factual claim, and any opening quote.

Verify solutions in a throwaway `git worktree`, never in the reader's tree:

```bash
set -e; set -o pipefail
WT="$(mktemp -d)/book-verify"
git worktree add --detach "$WT"
git diff --quiet --no-relative HEAD || git diff HEAD --binary --no-ext-diff --no-relative --src-prefix=a/ --dst-prefix=b/ | git -C "$WT" apply
git -C "$(git rev-parse --show-toplevel)" ls-files --others --exclude-standard -z | tar -C "$(git rev-parse --show-toplevel)" --null -T - -c | tar -x -C "$WT"
echo "$WT"
```

Shell state does not persist between Bash calls, so run all these commands in one call, and record the printed `$WT` path to use in later calls. `set -e` and `pipefail` stop the recipe when any step fails, so a failed apply can't leave you verifying the wrong code. The `git diff --quiet` guard skips the apply on a clean tree, where `git apply` would fail on empty input. The `git diff HEAD --binary` line copies the reader's staged and unstaged changes, binary files included, and its flags keep paths rooted at the repository whatever `diff.noprefix`, `diff.relative`, or an external diff driver say. The `ls-files` line, which works from any subdirectory, copies their untracked files that are not ignored, so the check runs against what they actually wrote. Compile and run the samples and exercise solutions in `$WT`, and when you are done run `git worktree remove --force "$WT" && rm -rf "$(dirname "$WT")"`. For a `concept` book there is no code to run, and verification means primary sources.

Publishing is blocked by a sample whose status is `failed` (unless it is intended and shown as wrong in the chapter) and by any claim that has no source: remove that claim from the chapter. A sample that compiles but can't run in this session publishes with the visible `proof` note from `book-page`.

## 4. Write

Write `book/chapters/NN-slug.html` following `book-voice`, `book-exercises` (every exercise is solved), and `book-interactives`. Update the verification record whenever the chapter changes.

## 5. Lint, review, fix

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-lint" book/chapters/NN-slug.html
```

Fix findings until it exits 0. Then dispatch the `book-reviewer` agent with four paths: the chapter path, the record path (`book/verification/NN.md`), the `BOOK.md` path, and the plugin path (`${CLAUDE_PLUGIN_ROOT}`). It returns JSON findings. Fix each one in the chapter source, or remove the claim or anecdote it can't trace, then update the record and lint again. A finding that starts with `Blocking:` stops the publish until it is fixed.

## 6. Build and publish

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-build" book
python3 "${CLAUDE_PLUGIN_ROOT}/bin/book-lint" book/dist/book.html
```

Take the URL from `BOOK.md`. Read the live artifact (Artifact with action "read" and that `url`) before publishing, because a publish to an artifact this session has not read is refused. Publish `book/dist/book.html` to that `url` and omit `capabilities` so the page keeps what it has. Never pass `force`: on a conflict, carry the live differences into the chapter source and publish again. If `BOOK.md` still says `url: pending`, the book was never published, so follow the first-publish steps in `book-page`.

## 7. Update BOOK.md

Mark the chapter `published`, add what it taught to "Facts already taught", record decisions, and add any new real event to "Hechos" with its date and source.
