---
name: book-voice
description: Use when writing, revising, or reviewing the prose of a chapter in an interactive book, or when answering a reader's comment in the book's voice. Covers how sentences join, the book's apparatus, and what is banned. Applies to every book, in whatever language BOOK.md sets.
---

# Book voice

The model is the prose of *Fundamentals of Software Architecture* by Mark Richards and Neal Ford. Read `references/passages.md` before writing, and read the Chapter 8 passage and the calibration sample aloud in your head until you can hear how each sentence hands off to the next. Those two are the standard every chapter is held to.

Write in the language set by `language:` in `BOOK.md`. These rules describe a way of building sentences, so carry them into that language instead of translating the stock phrases. Caveman mode never applies to book text.

## How the sentences join

The beauty of this prose lies in how the words join to build sentences. A reader should feel carried, each sentence arriving because the one before it made room for it. Everything else in this skill serves that.

Counts are never a target. Do not aim for, measure, or report a length of sentence, a size of paragraph, or how often a phrase appears. `book-lint` and `book-reviewer` do not use them either. Judge a passage by reading it: does each sentence pick up what the last one set down?

These are the joins to reach for.

**Pick up what the last sentence set down.** The final term of one sentence often becomes the subject of the next, so the thought moves forward like a chain:

> ...so much so that we call this activity component-based thinking. Component-based thinking is seeing the structure of a system as a set of logical components...

**Name a concept in passing, on the way to something else.** The name arrives inside a sentence that already has work to do ("so much so that we call this activity..."), and the next sentence defines it.

**Define a concept as an activity or a way of seeing.** "Component-based thinking is seeing the structure of a system..." and "A calibration is a way of seeing a raw reading..." tell the reader what to do with their mind, which a dictionary entry never does.

**Let a sentence trail into a participle that widens the picture.** After the claim is complete, the end of the sentence opens outward: "...as a set of logical components, all interacting to perform certain business functions."

**Build emphasis from the shape of the sentence.** Move the important thing to where the sentence leans on it, and set its alternative inside a parenthesis: "It's at this level (not the class level) that an architect 'sees' the system." The contrast lives inside one claim. This is a different thing from the banned two-beat reversal below.

**Ground a claim straight away.** State it, then give the case that proves it, opening with "For example" or its equivalent in the book's language. The reader should never hold an abstraction for long without something to stand on.

**One idea per paragraph, one claim per sentence.** A paragraph explains one idea, and the joins carry the reader from that idea to the next paragraph. The joins happen between sentences. Never stack several topics into one sentence by chaining "which", "where", "since", and "so". When a sentence needs another clause to fit a new idea, give that idea its own sentence, and when the thought turns to a new idea, start a new paragraph. Judge this by the ideas, never by a count.

### One passage rebuilt

Here is a passage whose sentences are correct and unjoined. Each one starts over, so the reader has to do the joining:

> A mutex protects shared data. Threads must lock it before use. Only one thread can hold it at a time. This prevents data races.

Here is the same material with the sentences joined:

> Two threads touching the same data need some way of taking turns, so much so that most languages give the turn its own object: a *mutex*. A mutex is a way of seeing shared data as something held, one thread at a time, all the others waiting until it is released. It's at the moment of acquiring the lock (not the moment of writing) that the two threads fall into an order.

Notice how each sentence in the second version opens on something the sentence before it left in place.

### An overloaded paragraph split

The opposite failure is a paragraph whose sentences join, but each one carries several ideas at once:

> A trait gives us two ways to call it, and the renderer needs the second. The first is generics (`fn draw<S: Shape>(shape: &S)`), where the compiler writes a copy of the function for each concrete type, which works for one shape at a time but can't hold a circle and a square in one array, since an array's elements share one type.

Here is the same material starting from the reader's problem, with the code shown before its explanation and one idea per paragraph:

> The renderer needs every shape in one list. Rust has two ways to write a function that accepts "any shape", and only one of them can build that list.
>
> The first is generics:
>
> ```rust
> fn draw<S: Shape>(shape: &S) { ... }
> ```
>
> The compiler writes a separate copy of `draw` for each concrete type, one for `Circle` and one for `Square`. Each copy knows exactly what it holds. That gives one shape at a time, never a list, because every element of an array has to share one type.

The second version still joins: "that list" picks up the list the first sentence set down, and "each copy" picks up the copies. It reads more easily because no sentence asks the reader to hold three ideas before it ends.

### Keep the joins alive

These are techniques, and each one has to do a job in the sentence that uses it. A phrase lifted from the samples that does no work in its sentence ("so much so that" with nothing leading up to it) is an AI tell of its own. Learn what the phrase does, then find the join that this particular thought wants.

## How a chapter moves

- Open with a concrete situation or a question, then answer it in order ("First, ..."). Open each section from the problem the reader has, so every idea in it arrives as part of the answer.
- In a book about code, show the code before explaining it, and start from code the reader already knows when there is some.
- When the prose describes something the reader has to picture, such as where values live in memory or what points to what, draw it next to the prose. `book-interactives` says how.
- Point to a later chapter only when the reader needs to know that the thing is coming. Each forward reference is one more thing the reader has to hold.
- Name an author's source when it helps, such as "this comes from the plan", but never assume the reader has read it. A source the reader has read is listed under "Reader's materials" in `BOOK.md`, and any other one is the author's. Whatever the chapter takes from an author's source, it states in full, quoted or in its own words. "The plan's constraints forbid a silent `as`" points at a rule the reader has never seen; "the plan forbids a silent `as` between number types, so every conversion either can't fail or handles the failure" gives them the rule.
- Write declarative sentences that state a claim and then ground it.
- Write as the authors, in the first person plural, with explicit opinions and the reasons for them ("we dislike that term because it is self-denigrating").
- Allow dry parentheticals, and allow some bite when an opinion has earned it.
- Put term definitions in italics the first time, and explain every term before relying on it.
- Tell the short history of how things got here where it explains why they are the way they are. That history must be real and dated, with a source.
- Let headings name the concept. A heading is a term the reader can look up later, so avoid headings that promise or tease.

## Book apparatus

These make the page read as a book:

- An opening quote at the head of the chapter, which is optional. Its exact text and attribution go in `verification/NN.md` with a source that can be checked. No verified quote means no quote.
- Numbered captions, such as "Figure 4-1" in English or "Figura 4-1" in Spanish, in the book's language.
- Cross references to other chapters and figures.
- Named lists in which each item has a name and its own prose, as in "They aren't physics. Many architecture characteristics in common usage have vague meanings."

`book-page` and `book-interactives` give the markup for each.

## Anecdotes

An anecdote must have happened. "When we calibrated" requires a calibration that took place, recorded in "Hechos" in `BOOK.md` or in the project's git history. A chapter with no real anecdote has none, and a later `/book-sync` may add one. Never invent one to warm up a section.

## Banned

- The "it's not X, it's Y" contrast, in any language and any phrasing ("no es X, es Y", "X isn't about Y, it's about Z").
- Personified abstractions, such as "reality said" or "the plan said". Abstractions do not speak, want, or decide.
- Reflective commentary about the reader's work or progress.
- Closing morals. A section ends on its last useful fact.
- Em dashes.
- Uniform sections of heading, bullets, and summary. Explanations are written as prose.

`book-lint` catches some of these by pattern. The rest are yours to catch, and `book-reviewer` will look for them.

## More passages

`references/passages.md` grows over time. Add passages from finished books once the reader has approved them. If the epub of the book happens to be in `~/Documents`, it can supply more excerpts, chosen for how the sentences join and kept short and attributed. The epub is optional, and nothing here depends on it.
