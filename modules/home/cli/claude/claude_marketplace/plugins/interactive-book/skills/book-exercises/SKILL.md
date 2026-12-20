---
name: book-exercises
description: Use when writing or revising an exercise in an interactive book chapter, including exercises for concept books. Covers the required shape, the exact HTML that book-lint checks, and how to teach reasoning through a solved problem.
---

# Book exercises

An exercise teaches reasoning, so it is always solved. A reader who gets stuck must find the whole path in the page: how to think about the problem, the solution explained, and how to know it worked. A task with no solution is a failure of the book.

When the book follows a project, exercises are the real next steps of the work. The reader writes the project code, and the exercise teaches it piece by piece.

## The shape

Every exercise has these parts, in this order:

| Part | `data-part` | Required | Content |
| --- | --- | --- | --- |
| The problem | `problem` | Yes | The task in concrete terms: real inputs, real outputs, the situation it comes from. |
| How to think about it | `thinking` | Yes | What we know, what we need, and the reasoning that connects them, before any solution. |
| A naive attempt | `attempt` | When one teaches something | A wrong or naive attempt, and why it fails. |
| The solution | `solution` | Yes | The solution, explained line by line. |
| How to verify | `verify` | Yes | The command or check, and what the reader should see. |
| What to improve | `improve` | Yes | What could be better next, with the reason it matters. |

Write every part in the book's voice (see `book-voice`). `book-lint` skips code, so the prose around it is what the reader and the reviewer judge.

Line by line means each line of the solution gets its own explanation of what it does and why it is there. A paragraph summarizing the whole solution does not count.

## The markup

```html
<section class="exercise">
  <h2>Exercise 3-1: The average that overflows</h2>
  <div data-part="problem">
    <p>A sensor reports two readings as <code>u8</code> values, and we need their average, also as a <code>u8</code>. Write <code>average(a: u8, b: u8) -&gt; u8</code> so that <code>average(255, 255)</code> returns 255.</p>
  </div>
  <div data-part="thinking">
    <p>We know both inputs fit in a <code>u8</code>, and we know their average fits too, because an average can never exceed the larger input. What we can't assume is that the sum fits, and the sum sits between the two. The question to answer, then, is where the intermediate value lives.</p>
  </div>
  <div data-part="attempt">
    <p>The first version most of us would write adds the two values and divides:</p>
    <pre><code class="language-rust">fn average(a: u8, b: u8) -&gt; u8 {
    (a + b) / 2
}</code></pre>
    <p>This fails for our own example. The sum of 255 and 255 is 510, which doesn't fit in a <code>u8</code>, so a debug build panics with <code>attempt to add with overflow</code> and a release build wraps around to a wrong answer.</p>
  </div>
  <details>
    <summary>Solution</summary>
    <div data-part="solution">
      <pre><code class="language-rust">fn average(a: u8, b: u8) -&gt; u8 {
    let sum = u16::from(a) + u16::from(b);
    (sum / 2) as u8
}</code></pre>
      <p><code>let sum = u16::from(a) + u16::from(b);</code> widens both inputs before adding them. A <code>u16</code> holds any sum of two <code>u8</code> values, so this addition can't overflow.</p>
      <p><code>(sum / 2) as u8</code> divides first and narrows afterward. The cast is safe here because the result is at most 255, which is exactly what we established while thinking about the problem.</p>
    </div>
  </details>
  <details>
    <summary>How to verify</summary>
    <div data-part="verify">
      <p>Add a test with <code>assert_eq!(average(255, 255), 255);</code> and run <code>cargo test</code>. The test passes, and the same assertion against the first attempt panics.</p>
    </div>
  </details>
  <details>
    <summary>What to improve</summary>
    <div data-part="improve">
      <p>The division rounds down, so <code>average(1, 2)</code> returns 1. If the readings feed a display, rounding to the nearest value may matter more than the extra line it costs.</p>
    </div>
  </details>
</section>
```

Rules `book-lint` enforces, each of which blocks publishing:

- The section has `class="exercise"` and contains `problem`, `thinking`, `solution`, `verify`, and `improve`.
- `solution`, `verify`, and `improve` each sit inside a `<details>`, on a child of it. A `data-part` placed on the `<details>` element itself does not count as inside.
- Every `<pre><code>` has a `language-*` class.

The `<summary>` labels are written in the book's language. Solutions start collapsed so the reader can try first, and they are always present in the page.

Escape `<`, `>`, and `&` inside code blocks, as in `-&gt;` above.

## The `concept` variant

When `BOOK.md` says `type: concept`, the markup and every part stay the same. The content changes:

- `solution` is explained step by step instead of line by line, each step carrying its reasoning.
- `verify` points at how to check the answer against primary sources, or how to test the reasoning on a new case.
- `attempt` shows the tempting wrong answer or the common misconception, and why it fails.

## Verifying a solution

Solutions in `code` books are compiled in a throwaway git worktree and never in the reader's tree, as `book-page` describes. Each exercise builds on what the reader actually wrote, so read the current code first, and mention any difference from the previous chapter's solution.
