---
name: runbook-writing-style
description: Use when writing a step-by-step technical runbook or migration guide that walks a reader through changing real config or code (CI pipeline migrations, Terraform/IaC changes, Makefile refactors, infra cutovers). Covers step structure, before/after code, Spanish voseo register, and dogfooding against a real target. Not for READMEs, API references, or decision records.
---

# Technical runbook / migration guide writing style

Applies when writing a step-by-step technical runbook or migration guide:
a doc that walks a reader through actually changing real config or code
(CI pipeline migrations, Terraform/IaC changes, Makefile refactors,
infra cutovers, etc.). Not for READMEs, API references, or decision-record
docs (a "decisions we made" doc can stay in a more neutral register; a
runbook telling someone what to do next should not). Load the
`google-dev-style` skill too: it still applies underneath (no emdashes,
etc.). This skill adds the structural and register conventions on top,
specific to this doc type.

## Language and register

If the source material or target doc is in Spanish, write in Spanish
using voseo (vos, not tú), informal and direct, matching how the team
that owns the doc actually talks. Do not switch to a formal/impersonal
register ("se debe", passive voice) — that register is fine for a
decisions-we-made doc, not for a runbook telling someone what to
physically do right now.

## The pattern, per step

1. **Heading**: imperative verb + exact object, never a vague noun
   phrase. ("Agregá el template `.tofu`", not "Configuración de
   OpenTofu" / "Add the `.tofu` template", not "OpenTofu configuration").
2. **Instruction**: one or two sentences, second person, says what to do
   right now.
3. **Real before/after code** (ANTES/DESPUÉS or BEFORE/AFTER), never the
   end state alone — show the diff the reader is meant to make. Anchor
   every step against either one running example carried through the
   whole doc, or the reader's real target if the doc is scoped to one
   system.
4. **A "why" aside, only when warranted**: something non-obvious, or a
   rule that contradicts instinct. Cite the source when there is one
   ("Las variables SIEMPRE van entre quotes, cita textual de la doc:
   [link]"). Skip the "why" for self-evident steps — padding every step
   with a rationale nobody asked for buries the ones that matter.

## Patterns to follow

- Titles are verbs, not topics.
- Every step shows real code, not just a description of the change.
- Note honestly what's still unresolved, in the doc's own voice (caps,
  a parenthetical aside) — but only what's *actually* still unresolved.
  Don't leave something flagged as open if the source-of-truth doc it's
  built from already resolved it.
- Light personality/humor in a title or aside is fine and often better
  than none — but never let it replace the precision of the content
  underneath it.

## Patterns to avoid

- A bullet with no verb and no code ("ECR: push de imágenes a ambas
  regiones en cada deploy.") — states an outcome, not an action.
- Mixing concerns that don't belong in this step's layer (app config,
  deploy strategy) into a doc scoped to one layer (the pipeline, the
  IaC).
- Dangling list items or half-written asides left over from drafting.
- Terminology that's since been renamed elsewhere in the same
  project/source-of-truth doc.

## Before publishing: dogfood it against a real target

- Walk the doc as the least experienced person who'll use it, against
  one real target (a real repo's actual current state, not just the
  running example) — not a hypothetical.
- Flag, explicitly, anywhere a shown value could legitimately differ per
  target (default branch name, a folder's real path, a runtime). Never
  let the reader assume the illustrative value is literal — a
  `master`/`main` mismatch is the classic silent failure: no error, the
  step it gates just never runs.
- If a code pattern is genuinely stack-specific (Python vs. Node vs.
  Docker build, zip vs. Serverless Framework), say so and name the
  invariant that has to carry over — don't imply the shown snippet is
  universal.
- Don't claim a thing "wasn't touched" or "stays the same" if an earlier
  step in the same doc already changed it.
- When something is declared with no default on purpose (an
  intentionally-required variable, say), say *where* its value actually
  gets supplied downstream, not just *why* it has no default — knowing
  the constraint without knowing the answer is worse than not asking.
