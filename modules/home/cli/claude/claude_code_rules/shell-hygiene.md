# Shell and process hygiene

Traps hit in past sessions, in the Bash tool on these machines:

- Bare `ls` can hang (zsh alias): use `command ls`, `find` or `stat`.
- Never start a TUI program (`kvim`, `nvim`, `htop`) without `--headless`
  or a pseudo-terminal: it waits for a terminal and hangs the shell.
- `timeout N script -qfc "prog"` kills only `script`; `prog` and its
  children (LSP servers) survive as orphans. Put it inside, with
  `--foreground` or the TUI cannot read the terminal and does nothing:
  `script -qfc "timeout --foreground N prog"`. Start test editors with
  `-n`: a killed one leaves a swap file whose prompt blocks the next run.
  After any test that starts processes, check `ps` for leftovers and kill
  them by PID before reporting done.
- `pkill -f <pattern>` also matches the Bash tool's own shell when the
  pattern appears in the command, and kills it. Kill by PID from `pgrep`.
  For the same reason `until ! pgrep -f <pattern>` never ends: the loop's
  shell carries the pattern and finds itself. Wait by PID (`wait $pid`,
  `while kill -0 $pid`), or bracket a letter: `pgrep -f "[p]ytest"`.
- zsh does not word-split `$VAR`: `kill $PIDS` with spaces fails. Write the
  PIDs out or use an array.
- `git stash push --keep-index -u -- <paths>` errors on untracked paths
  but still stashes the whole tree. To commit part of the work, stage it
  and commit; don't stash the rest. If it happened, `git stash apply`
  restores it.
- The zsh prompt runs a background `git fetch --all` in repos
  (`_git_auto_fetch` in `zsh.nix`, logged to `.git/FETCH_LOG`). There is
  no IDE: when a git error looks like a concurrent fetch, check that log.
- Write scratch scripts with the Write tool, not a heredoc inside a long
  command: if that command is killed, the file is never written.
- `/tmp` (the scratchpad included) is wiped on every reboot: never keep work there.
  A clone for an upstream PR, or anything that must survive, goes in `~/dev`.
- Read a file with the Read tool before editing it, even after `cat`.
- Dotfiles under `~` are symlinks into the read-only Nix store: `cp -L`
  copies the 0444 mode, so the next `cp` onto that copy fails. Use
  `install -m 644 <src> <dst>` instead.
- Give `rm` literal absolute paths (`rm -f /tmp/claude-1000/.../out/*`), never `cd "$VAR"; rm out/*`: auto mode cannot resolve the target and stops to ask.
- Never open GUI windows on the user's sway session: they land on the workspace the user is on and rearrange the tiling. Browser MCP servers run headless. To capture another GUI app, start a separate compositor (`WLR_BACKENDS=headless sway -c <conf>`, launched with `WAYLAND_DISPLAY` unset), point the app at its socket, capture with `grim`, and stop it by PID afterwards.
- Cypress (Electron) on the NixOS hosts exits 1 with no message: it tries Wayland and lacks libraries. Run it through `env -u DISPLAY -u WAYLAND_DISPLAY -u NIXOS_OZONE_WL -u XDG_SESSION_TYPE -u SWAYSOCK ELECTRON_OZONE_PLATFORM_HINT=x11`, with `Xvfb` on `PATH` (`xorg.xorgserver`; Cypress starts it itself) and `NIX_LD_LIBRARY_PATH` set to `lib.makeLibraryPath` of the Electron libraries (glib, nss, nspr, gtk3, at-spi2-atk, cups, dbus, mesa, libgbm, alsa-lib, libxkbcommon, the `xorg.libX*` set, `stdenv.cc.cc.lib`).
- The locale prints decimals with a comma (`0,12s`), so `$EPOCHREALTIME` and `time` output break arithmetic in Python or `bc` (`bc` is not installed either). Time with integer nanoseconds: `date +%s%N`.

When debugging, reproduce against the old build, shrink to a minimal
config, and trace the code until the cause is concrete instead of guessing.
