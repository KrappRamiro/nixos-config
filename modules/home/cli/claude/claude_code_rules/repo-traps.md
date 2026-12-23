# Traps and practices, per repo

Every repo keeps a "Traps and practices" section in its `CLAUDE.md`: what
cost time once and the code does not explain. Grow it without being asked.

- When something costs time in a session (a test that fails for a
  non-obvious reason, a tool that behaves unexpectedly, a check the user
  had to point out, a correction from the user about how to work) and it
  would cost time again in other sessions, add one bullet before finishing
  the task: the trap and the fix, not the story. A one-off gets no bullet.
- Put it in the matching group. If `CLAUDE.md` has no such section, add it.
  If the repo has no `CLAUDE.md`, ask before creating one.
- Update an existing bullet instead of adding a near duplicate. Skip what
  the repo's docs already say.
- A lesson about the shell or the machine, not the repo, belongs in the
  global `shell-hygiene` rule instead: propose that change in
  `~/nixos-config`.
- Commit the bullet with the work it came from, and name the added bullets
  in the final report.
- In personal repos the `git-accounts` rule applies: no work identifiers in
  the bullet.
- Sites made from the web-starter template keep their own traps in
  `docs/site.md`, not in `CLAUDE.md`, which the template owns. A trap that
  would help every site goes to web-starter as a pull request.
