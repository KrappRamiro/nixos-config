# Interactive book plugin design

## Intent

The user wants to learn any subject by reading an interactive book instead of
reading explanations in a terminal. Each book is a private claude.ai Artifact
that grows across many Claude Code sessions. It has to feel written by a real
person, and every session has to know how to extend it without breaking it.

This spec covers the reusable system: a Claude Code plugin installed from this
repo. The first book is a separate project that starts after this one ships.

## Goals

- `/book-new`, `/book-chapter`, and `/book-sync` cover a book's whole life.
- Any future session can continue a book by reading one file in the project.
- Every book shares one visual identity, like a publisher's series.
- Prose rules that a script can check are enforced by a script.
- Every code sample and factual claim in a chapter is verified before publish, to
  the limits set in the Verification section.

## Non-goals

- Running real compilers or hardware in the browser. Interactive pieces are
  simulations that reproduce the real logic.
- Publishing books to other people. Books stay private unless the user shares
  one.
- Replacing project specs or plans. A book teaches from them.

## Anti-goals

The plugin fails even if it works technically when:

- A chapter reads as AI-written.
- A chapter invents an anecdote. "Cuando calibramos" must have happened.
- An exercise gives a task without showing how to solve it.
- A reader meets a term the book never explained.
- Code appears without syntax highlighting or without explanation.

## Reader's workflow

1. Claude writes the chapter before the reader touches the code or topic.
2. The reader reads it, uses the interactive pieces, and comments on paragraphs.
3. The chapter ends with solved exercises, which are the real next steps of the
   work when the book follows a project.
4. The terminal is for compiling, gates, code review, and errors. An error that
   teaches something becomes a note in the chapter.

The reader writes the project code. Books teach it piece by piece.

## Approaches

| Approach | Trade-off | Outcome |
| --- | --- | --- |
| One skill folder | Simple, but Claude reviews its own prose | Rejected |
| Skill plus reviewer agent | Independent review, no commands or hooks | Rejected |
| Own plugin | Commands, agent, skills, and a blocking lint hook in one unit | Chosen by the user |

The user chose the plugin because the build effort falls on Claude and the
commands and hook are worth having.

## Decisions made by the user

- The book replaces the terminal as the place to learn.
- Language is a per-book field in `BOOK.md`. The default is English, chosen by the
  user because the voice comes from an English book.
- Prose clones the style of *Fundamentals of Software Architecture*.
- Short attributed excerpts of that book go in the voice reference. The user
  accepts this for a public repo.
- Visual identity is the "lab manual" look (mockup B), shared by all books.
- All code has syntax highlighting, including inside interactive blocks.
- Exercises are always fully solved and teach reasoning.
- The system is a plugin added to this repo's Claude setup.

## Plugin layout

Location: a local marketplace in this repo, registered through
`programs.claude-code.marketplaces` with a non-reserved key and enabled through
`settings.enabledPlugins`. Claude's call: a local directory needs no new repo or
flake input.

```text
modules/home/cli/claude_marketplace/
  .claude-plugin/marketplace.json
  plugins/interactive-book/
    .claude-plugin/plugin.json
    commands/book-new.md
    commands/book-chapter.md
    commands/book-sync.md
    agents/book-reviewer.md
    hooks/hooks.json
    skills/book-voice/SKILL.md          # plus references/ with excerpts and samples
    skills/book-exercises/SKILL.md
    skills/book-page/SKILL.md           # page contract, build, publish steps
    skills/book-interactives/SKILL.md   # catalog of interactive components
    assets/shell.html                   # shared page, tokens, nav, runtime JS
    assets/components/                  # reusable interactive components
    bin/book-build                      # assembles the page
    bin/book-lint                       # blocking checks
```

## Per-book files

Each project with a book keeps its source in the project:

```text
book/
  BOOK.md              # the entry point for future sessions
  chapters/NN-slug.html
  dist/book.html       # generated, published, not edited by hand
```

`BOOK.md` holds the artifact URL, subject, audience, reader level, chapter list
with status, the facts already taught, book-specific decisions, and the real
events available as anecdotes. `/book-new` adds one line to the project's
`CLAUDE.md` pointing at it. Rules that apply to all books live in the plugin.

A book is one published HTML page assembled by `book-build`, with chapters
reached by `#cap-N` anchors. Claude's call: one page keeps comment anchors stable
and needs no runtime loading. The page limit of 16 MB is far above a text book.

## Commands

- `/book-new <tema>`: asks about audience and goal, proposes a table of contents,
  and after approval creates `book/`, `BOOK.md`, and the artifact with a cover and
  an index.
- `/book-chapter [n]`: reads `BOOK.md` and the reader's current code, researches
  the topic, verifies code and claims, writes the chapter, runs `book-lint`,
  dispatches `book-reviewer`, fixes its findings, builds, reads the live artifact,
  and publishes to the same URL.
- `/book-sync`: reads paragraph comments and progress, answers each comment,
  records new real events, corrects the chapters involved, and republishes.

Claude's call on code that does not exist yet: `/book-chapter` verifies solutions
in a throwaway git worktree and never touches the reader's tree. Each chapter
builds on what the reader actually wrote, so it reads the current code, and it
mentions any difference from the previous chapter's solution.

Claude's call on real events: `BOOK.md` has a "Hechos" section. The `CLAUDE.md`
line tells ordinary sessions to append teaching errors and surprises there, and
`/book-chapter` also mines git history and project notes. A chapter with no real
anecdote simply has none, and `/book-sync` may add one later.

## Book types

Claude's call, since the user wants books on any subject: `/book-new` records
`type: code` or `type: concept` in `BOOK.md`.

- `code`: the shape and checks in this spec apply, and `book/` lives in the
  project.
- `concept`: `book/` lives in a dedicated directory, the solution is explained
  step by step instead of line by line, and verification means primary sources.

## Voice

`book-voice` turns the approved style into rules:

- Open with a concrete situation or a question, then answer it in order.
- Mid-length declarative sentences that state a claim and ground it with
  "Por ejemplo".
- Authors' "nosotros", with explicit opinions and their reasons.
- Dry parentheticals, short history of how things got here, and italics when a
  term is first defined.
- Book apparatus: attributed opening quote, "Figura 4-1" captions, cross
  references, named lists with a paragraph each.

The target is how the words join to build sentences. Counts of words, sentences,
or paragraphs are never a target, and neither `book-lint` nor `book-reviewer` uses
them. What matters:

- Each sentence picks up what the last one set down, often by repeating its final
  term as the new subject: "...we call this activity component-based thinking.
  Component-based thinking is seeing the structure of a system..."
- Concepts get named in passing ("so much so that we call this activity...") and
  defined as an activity or a way of seeing.
- Sentences trail into a participle that widens the picture ("all interacting to
  perform certain business functions").
- Emphasis comes from sentence shape ("It's at this level (not the class level)
  that an architect 'sees' the system"), with a parenthetical contrast.

Headings name the concept, and real, dated history appears where it explains why
things are the way they are.

The reference holds excerpts from the book, one per trait, and samples approved
by the user. Approved passages from finished books are added over time.

Banned: "no es X, es Y" patterns, personified abstractions, closing morals,
commentary about the reader's work, em dashes, and uniform heading-bullets-summary
sections. Caveman mode never applies to book text.

## Exercises

Every exercise follows this shape:

1. The problem, in concrete terms.
2. How to think about it: what we know and what we need.
3. A wrong or naive attempt when one teaches something, and why it fails.
4. The solution, explained line by line.
5. How to verify it.
6. What could be improved next.

Solutions start collapsed so the reader can try first, and they are always
present in the page.

## Page and interactivity

- `shell.html` carries the design tokens of the lab manual look, option B in
  `2026-11-01-interactive-book-mockups.html` next to this spec: condensed display
  type, a technical sans body, a mono face, grid paper, a blue accent, and an
  orange highlight. Claude's call: tokens cover light and dark themes.
- Highlighting uses Prism's UMD build from cdnjs at an exact version, with token
  colors in the page's own CSS, because the artifact CSP blocks external
  stylesheets. Live code blocks in interactive components use the same highlighter.
- Diagrams use native Mermaid, or inline SVG with the same bold style.
- Components: slider with live code values, step-through execution, simulators,
  and tabs for before and after code.
- Capabilities: `comments` for paragraph comments, `db` plus `user` for reading
  progress that Claude reads back, and `sample` for an "ask the book" box. The
  page must work when any capability resolves to `null`.
- "Ask the book" keeps each question as a tabbed thread with follow-ups. Threads
  live in the `db` collection `doubts`, and `/book-sync` reads them to learn what
  confused the reader.
- The "ask the book" prompt requires formatting on every turn: inline code for
  identifiers, tagged fences for samples, bold for key ideas, italics for new terms.
- "Ask the book" answers arrive as Markdown. The page renders them with marked,
  sanitizes the HTML with DOMPurify, and highlights code blocks with Prism.

## Verification

- Code samples compile or run in the project when that is possible.
- Code that compiles but cannot run in the session, such as firmware that needs
  hardware, publishes with a visible note to the reader, for example "compilado,
  no probado en placa". This is the user's decision.
- Code that does not compile, and claims with no source to check them against,
  block publishing.
- API claims are checked against the project's locked versions or primary
  documentation.
- `book-lint` blocks publishing on em dashes, banned phrases, code blocks without
  a language class, exercises missing a part of the shape, and sections that are
  mostly bullets. A `PreToolUse` hook on `Artifact` runs it for files under
  `book/dist/`.
- `book-reviewer` runs without the writing context and reports AI tells, level
  jumps, undefined terms, incomplete exercises, and unverified claims.

## Constraints

- This repo is meant to become public. The plugin holds no work identifiers,
  client names, or project paths.
- Settings are read-only Nix store files, so the plugin installs declaratively and
  activates with `just deploy`.
- A publish to an artifact the session has not read is refused, so commands read
  the artifact first.

## Left to the builder

- `book-lint` and `book-build` language and how they get an interpreter on all
  three hosts.
- Exact hook payload handling, and exact Prism and font versions.
- The banned phrase list beyond the patterns named here.
- Which excerpts from the appendix go in the voice reference.

## Appendix: voice source material

Excerpts provided by the user, from *Fundamentals of Software Architecture* by
Mark Richards and Neal Ford (O'Reilly).

- Opening with a question: "The job 'software architect' appears near the top of
  numerous lists of best jobs across the world. Yet when readers look at the other
  jobs on those lists (like nurse practitioner or finance manager), there's a clear
  career path for them. Why is there no path for software architects?"
- Ordered answer: "First, the industry doesn't have a good definition of software
  architecture itself."
- Opinion with a reason: "Many organizations describe these features of software
  with a variety of terms, including nonfunctional requirements, but we dislike
  that term because it is self-denigrating."
- History: "That was a safe assumption a decade ago, when virtually all systems
  were monolithic."
- Dry parenthetical: "Libraries are usually compile-time dependencies (with notable
  exceptions like dynamic link libraries [DLLs] that were the bane of Windows users
  for many years)."
- Named list entry: "They aren't physics. Many architecture characteristics in
  common usage have vague meanings."

User-chosen passage, the main reference for how sentences join (Chapter 8):

> Identifying and managing logical components is a part of architectural thinking
> (see Chapter 2), so much so that we call this activity component-based thinking.
> Component-based thinking is seeing the structure of a system as a set of logical
> components, all interacting to perform certain business functions. It's at this
> level (not the class level) that an architect "sees" the system.

More passages from the book, grouped by the craft they show:

- Analogy that opens a definition (Chapter 8): "Think about the floor plan of a
  typical Western house, as illustrated in Figure 8-1. Notice the floor plan is made
  up of various rooms (such as a kitchen, bedrooms, bathrooms, a living room, an
  office, and so on), each serving a different purpose. These rooms represent the
  building blocks, the components, of the house."
- Analogy carried over to the subject (Chapter 3): "To use a physics analogy,
  software systems model complex systems, which tend toward entropy (or disorder).
  In a physical system, energy must be added to preserve order. The same is true for
  software systems: architects must constantly expend energy to ensure structural
  soundness, which won't happen by accident."
- Opinion with some bite (Chapter 20): "Calling something a 'best practice' implies
  that the architect has a clear duty, anytime a particular situation arises, to
  utilize that practice. Calling it a better practice would at least brook some
  argument, but no, we call it the best practice, allowing architects to shut off
  their brains and always follow the same solution."
- Plain stakes (Chapter 23): "No matter how brilliant your technical ideas, if you
  can't convince managers to fund those ideas and developers to build them, your
  brilliance will never manifest."
- Concrete advice with a human reason (Chapter 2): "Once you check email, your
  morning is over and your day has started. Get your 20 minutes in while your mind
  is fresh and before distractions take over."
- A story that lands on a lesson (Chapter 2): "The company had noticed the rise of
  Windows, but the business market was still DOS...until it abruptly wasn't."
- A sentence that lists real opposition (Chapter 25): "...almost every decision you
  make as a software architect will be challenged: by developers who think they know
  more, by other architects who think they have a better idea or way of approaching
  the problem, and by stakeholders who think your solution is too expensive or will
  take too much time."

English sample approved by the user, which is the model for new chapters:

> Turning a voltage into a percentage depends on knowing what dry and wet look like
> to one particular sensor, so much so that we give this pair of measurements its
> own name: a *calibration*. A calibration is a way of seeing a raw reading as a
> position between two known points, the driest and the wettest the sensor can
> report. It's only against those two points (never on its own) that a reading
> means anything at all.

Earlier Spanish sample, approved before the switch to English:

> El sensor capacitivo de este proyecto entrega una tensión, y el firmware debe
> convertirla en un porcentaje que una persona pueda leer en el display. Cada unidad
> responde distinto, de modo que ninguna fórmula sirve para todas. Hay que medir el
> sensor seco, medirlo mojado y conservar ambos valores. A ese par lo llamamos
> *calibración*.
>
> La primera versión de nuestro firmware resolvía esto con una función suelta, que
> recibía la lectura y los dos límites como tres enteros (`u16`). Funcionaba, pero
> nada impedía pasar los límites invertidos. ¿Por qué debería compilar un programa
> con una calibración que sabemos imposible? Preferimos que no compile. Por ejemplo,
> si escribimos `Calibration::new(780, 2309)` en una constante, el compilador ejecuta
> la validación y frena el build antes de que el código llegue a la placa.
