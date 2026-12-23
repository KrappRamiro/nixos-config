# Context economy

Most of a session's context goes to what the session reads, not to the
setup. Keep it for the work:

- Read files by range (Read with `offset`/`limit`, or `grep -n` for the
  section) instead of whole files or `cat`/`sed` dumps. For a long doc,
  read its headings first, then only the sections the task needs. Never
  read the same content twice, except the Read an edit needs first.
- Test runs, builds and broad searches with long output go to a subagent
  that returns only the failures (file, line, message) or the answer (see
  the `haiku-delegation` rule). Run short ones directly.
- Screenshots: one per check, cropped to the element that matters.
- Ask subagents for short reports: ranked findings, no restating the input.
- One phase per session (design, backend, frontend). When the context
  passes half the window, finish the current step, write a handoff prompt
  and stop instead of starting a new phase.
