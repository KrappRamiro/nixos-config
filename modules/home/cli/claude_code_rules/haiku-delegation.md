# Delegate cheap work to Haiku

Haiku costs a fraction of the session model and keeps tool output out of
the main context. Use the Agent tool with `model: "haiku"` for:

- Running checks, linters, test suites and builds, and reporting only the
  failures with file, line and message.
- Broad searches across a repo ("where is X used", "list every endpoint
  that returns Y"), reporting paths and line numbers, not file dumps.
- Small, mechanical edits that follow a precise plan (a task copied in
  full, with exact names and tests). Review its diff before committing.

Keep for yourself: design, debugging, security-sensitive code, anything
whose plan leaves real choices open, and final review (use the most
capable model for a whole-branch review). Run Haiku agents one at a time
unless the user asks for parallel ones. Give each one the full context it
needs: it starts cold. Pieces that fit the `delegate-local` rule (the
self-hosted model) go there first when the desktop's model is reachable.
