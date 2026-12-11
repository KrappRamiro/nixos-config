---
name: delegate-local
description: Use when work can be split into self-contained pieces that a capable but weaker model can do on its own, before doing them yourself. Covers research (investigate the codebase, answer a question with evidence) and execution (apply a planned change, write tests or docs to a spec, fix lint). Hands each piece to the self-hosted model on the user's desktop through claude-local-task (agent runs) or ask-local (one-shot text chores), which do not use Claude usage. You stay the planner, router and reviewer.
---

# Delegate work to the local model

The user runs self-hosted models on their desktop GPU. `claude-local-task`
starts a full Claude Code agent against one of them, in a throwaway copy of
the repository, and returns either a report or a patch. The local agent
plans its own steps and uses its tools freely inside the limits you set.
Your job: split the work, write the briefs, pick the model, then judge and
combine what comes back.

## When to delegate

Good candidates:

- **Research**: questions whose answer is in the repository. "How does X
  work", "where is Y configured", "which modules do Z", "what would break
  if we change W". Several independent questions can each go to their own
  run.
- **Execution**: the change is decided and can be written as a spec with
  files, edits and a check. Applying a pattern across files, boilerplate,
  renames, tests or docs for described code, lint fixes.

Keep for yourself:

- Design decisions, debugging an unknown cause, anything where a wrong
  answer is expensive and hard to spot in review.
- One-line edits (the brief costs more than the edit).
- Anything touching secrets or credentials.
- Web research. The local agent's WebFetch summaries are unreliable (in a
  test it read a README and wrongly reported that a documented feature did
  not exist). Do web research yourself.

## Small text chores: `ask-local`

For text in, text out with no repository context, skip the agent:
`ask-local` sends one prompt straight to the model and prints the answer
in seconds. Good for summarizing pasted text or logs, rewording,
translating, turning prose into a list, suggesting names, classifying
lines. Not for code edits or anything that needs the codebase.

```bash
printf 'Three user-facing bullets from this changelog:\n%s\n' "$text" | ask-local
ask-local -s "Answer with one word." "Is this line an error or a warning? ..."
```

- Default model `qwen4` (~45 to 60 tokens/s), the same one `claude-local-task` uses.
- Thinking is off: with it on, Qwen can spend the whole token budget
  thinking and return no answer. `-T` turns it on, with a bigger `-n`.
- Read the answer critically before using it; say it came from the local
  model.

If `claude-local-task` or `ask-local` exits 3 (server unreachable, for example away from
home), say so in one line and do the work yourself.

## Pick the model (`-m`)

You are the router: choose per task. One model is in VRAM at a time and
switching costs about 10 to 30 seconds, so group runs by model.

| `-m` | Model | Speed | Use for |
|------|-------|-------|---------|
| (default) `qwen` or `qwen4` | Qwen4-35B-A3B MoE, Q4, 128k context | ~45 to 58 tokens/s, prompts ~1750 tokens/s | Everything: research, multi-file edits. Passed 26 of 28 eval runs on this repo and 5 of 6 on larger private codebases. |
| `qwen-27b` | Qwen3.8-27B dense, Q4, 96k context | ~8 tokens/s | Second opinion only: passed 8 of 15 eval runs, slower and weaker than Qwen4. |
| `qwen-fast` | Qwen3.6-35B-A3B MoE, Q4, 200k context | ~47 tokens/s | When a task needs more than 128k of context. Older and weaker than Qwen4. |
| `gemma` | Gemma 4 26B-A4B, IQ4_XS | ~115 tokens/s | Fast second opinion; not evaluated on agent tasks. |

A typical run on the default model takes 2 to 15 minutes, so start runs in the background.

## Write the brief

The local agent sees only the brief and the repository. Give it a goal and
boundaries, not a script, and say what to hand back.

Research brief:

1. The question, in one or two sentences.
2. Scope: which directories or files matter, what to ignore.
3. What a good answer contains (for example: file:line evidence, a list,
   a recommendation with trade-offs).

The report format (Answer, Evidence, Open questions, Confidence) is added
automatically.

Execution brief:

1. Goal in one sentence.
2. Exact files to change or create.
3. What to change in each: names of functions, options or keys, short code
   snippets when the shape matters.
4. Constraints: what must not change, style rules (no em dashes, comment
   language), formatter.
5. How to verify: the exact command and what passing looks like.

One question or one change per run. Split bigger work into several runs.

The local model has a 128k context window and can still run out of it on
large repositories, mostly by reading whole long files. Do part of the search
for it: name the files and, in long ones, the functions or line ranges to
look at (`grep -n` them first), so it reads 200 lines instead of 2000.

## Run it

```bash
# research: report on stdout
claude-local-task -r -n modules-audit -f /path/to/brief.md
# execution: patch to review
claude-local-task -n add-option -f /path/to/spec.md -c .machine-name \
  -a 'Bash(just check:*)'
```

- Tools: research gets Read, Glob, Grep, WebFetch; execution gets Read,
  Edit, Write, Glob, Grep. Add only the Bash commands the task needs with
  `-a`, never bare `Bash`.
- `-c FILE` copies a gitignored file the task needs (`.machine-name` in
  nixos-config, an `.env` with no secrets).
- Runs queue up: start several in the background and each waits for the
  one before it. Wait for completion notices instead of polling.
- `-t MINUTES` is the time limit once the run starts (default 30).

## Review and combine

- **Reports**: check the evidence before you rely on a claim; open the
  cited lines. Treat a report as a lead, not a fact. When several reports
  answer parts of one question, combine them and resolve contradictions
  yourself.
- **Patches**: read the whole patch. Right files, nothing extra, no deleted
  code you did not ask to delete, no invented APIs. Apply with
  `git apply <patch>`, then run the real check yourself.
- If a result is close, finish it yourself. If it is wrong, rerun once
  with a sharper brief that says what went wrong, then do it yourself.

In the report to the user, say which parts the local model did.
