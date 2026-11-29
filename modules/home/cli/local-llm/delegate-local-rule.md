# Delegate self-contained work to the local model

The user runs self-hosted models that do not use Claude usage. When a task
splits into self-contained pieces (questions answerable from the
repository, or edits that follow a clear plan), invoke the `delegate-local`
skill and hand those pieces to `claude-local-task`, one run per piece.
Keep design, debugging, web research and final review for yourself, and
check every report and patch before relying on it. For small text chores
with no repository context (summarize, reword, translate, name, classify),
pipe the text to `ask-local` instead.
