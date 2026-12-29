# Delegate cheap work to Haiku

Haiku costs a fraction of the session model and keeps tool output out of
the main context, but it starts cold and you then read its report. Use the
Agent tool with `model: "haiku"` when the work is big enough to repay that:

- Test suites, builds and linters with long output, reporting only the
  failures with file, line and message.
- Broad searches across many files ("list every endpoint that returns
  Y"), reporting paths and line numbers, not file dumps.
- Mechanical edits across many files that follow a precise plan (a task
  copied in full, with exact names and tests). Review its diff before
  committing.

Work directly when a handful of tool calls would do: one quick check, a
simple search, a few edits.

Keep for yourself: design, debugging, security-sensitive code, anything
whose plan leaves real choices open, and final review (use the most
capable model for a whole-branch review). Run Haiku agents one at a time
unless the user asks for parallel ones. Give each one the full context it
needs: it starts cold. If the `delegate-local` rule (the self-hosted model)
is loaded in this session, pieces that fit it go there first when the
desktop's model is reachable.
