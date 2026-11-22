# Shell and process hygiene

Traps hit in past sessions, in the Bash tool on these machines:

- Bare `ls` can hang (zsh alias): use `command ls`, `find` or `stat`.
- Never start a TUI program (`kvim`, `nvim`, `htop`) without `--headless`
  or a pseudo-terminal: it waits for a terminal and hangs the shell.
- `timeout N script -qfc "prog"` kills only `script`; `prog` and its
  children (LSP servers) survive as orphans. Put `timeout` inside:
  `script -qfc "timeout N prog"`. After any test that starts processes,
  check `ps` for leftovers and kill them by PID before reporting done.
- `pkill -f <pattern>` also matches the Bash tool's own shell when the
  pattern appears in the command, and kills it. Kill by PID from `pgrep`.
- zsh does not word-split `$VAR`: `kill $PIDS` with spaces fails. Write the
  PIDs out or use an array.
- Write scratch scripts with the Write tool, not a heredoc inside a long
  command: if that command is killed, the file is never written.
- Read a file with the Read tool before editing it, even after `cat`.

When debugging, reproduce against the old build, shrink to a minimal
config, and trace the code until the cause is concrete instead of guessing.
