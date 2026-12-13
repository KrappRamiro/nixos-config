#!/usr/bin/env bash
# Unattended queue of local-LLM tests that needs no Claude session between
# steps. See docs/local-llm/README.md, "Overnight runs".
#
#   docs/local-llm/eval/overnight.sh [NIGHT_DIR]
#
# NIGHT_DIR defaults to ~/.local/share/local-llm-eval/overnight/<today>. A
# new folder gets the steps of overnight-steps/ copied into its queue/;
# relaunching with the same folder resumes: finished steps
# (steps/<name>.done) are skipped and a half-done step resumes from its first
# missing run. Files added to queue/ while it runs are picked up between
# steps, in name order.
#
# Each step file defines `requires` (exit 0 when it can run; a step whose
# requirements are missing waits, it is never skipped) and `run`. A step
# that fails is retried up to 3 times, later steps first.
#
# Pause: touch NIGHT_DIR/PAUSE (finish the current run) or PAUSE-NOW (stop
# it, it is repeated); rm the file to resume. status.txt is rewritten every
# minute. DRY_RUN=1 prints what would run, without servers or runs.
set -uo pipefail
EVAL=${OVERNIGHT_EVAL:-$(cd "$(dirname "$0")" && pwd)}
# Run from a copy: bash reads a script as it runs, so editing this file in
# the repository during a night would break the running queue.
if [ -z "${OVERNIGHT_COPY:-}" ]; then
  copy=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/overnight-XXXX.sh")
  cp "$0" "$copy"
  OVERNIGHT_COPY=$copy OVERNIGHT_EVAL=$EVAL exec bash "$copy" "$@"
fi
# Variables of the Claude Code session that started us would leak into
# claude-local (effort, transcript settings): drop them.
for v in $(compgen -e); do
  case $v in CLAUDE_LOCAL_*) ;; CLAUDE* | ANTHROPIC*) unset "$v" ;; esac
done
NIGHT=${1:-${NIGHT:-$HOME/.local/share/local-llm-eval/overnight/$(date +%Y%m%d)}}
mkdir -p "$NIGHT/queue"
# The service passes the `current` link: work in the folder it points to.
NIGHT=$(readlink -f "$NIGHT")
export NIGHT
. "$EVAL/overnight-lib.sh"
CURRENT_LINK=$HOME/.local/share/local-llm-eval/overnight/current

if [ -z "$(command ls -A "$NIGHT/queue")" ]; then
  cp "$EVAL"/overnight-steps/*.sh "$NIGHT/queue/"
  log "new night in $NIGHT, commit $(repo_commit)"
fi
dry || ln -sfn "$NIGHT" "$CURRENT_LINK"
echo "start $(date -Iseconds) claude $(claude --version 2> /dev/null | head -1) llama.cpp $(llama-server --version 2>&1 | grep -o 'build [0-9]*' | head -1) commit $(repo_commit)" >> "$NIGHT/versions.txt"

# --- status, PAUSE-NOW and hourly backup, in the background ---------------
status_loop() {
  local n=0
  while :; do
    {
      echo "time      $(date '+%F %T')"
      echo "step      $(cat "$NIGHT/current-step" 2> /dev/null || echo -)"
      echo "run       $(cat "$NIGHT/current-run" 2> /dev/null || echo -)"
      echo "server    $(cat "$NIGHT/own.name" 2> /dev/null || echo none)"
      echo "vram      $(vram_used) MiB used"
      echo "ram       $(mem_avail_gb) GB available"
      echo "disk      $(disk_free_gb) GB free"
      [ -e "$NIGHT/PAUSE" ] || [ -e "$NIGHT/PAUSE-NOW" ] && echo "PAUSED    (rm $NIGHT/PAUSE or PAUSE-NOW to resume)"
      [ -f "$NIGHT/waiting" ] && cat "$NIGHT/waiting"
      echo "done      $(command ls "$NIGHT/steps" | grep -c '\.done$') steps; queue: $(command ls "$NIGHT/queue" | tr '\n' ' ')"
      echo "runs      $(($(cat "$DATA/results.csv" 2> /dev/null | wc -l) - 1)) graded; last:"
      tail -n 3 "$DATA/results.csv" 2> /dev/null | cut -d, -f1-8
    } > "$NIGHT/status.tmp"
    mv "$NIGHT/status.tmp" "$NIGHT/status.txt"
    if [ -e "$NIGHT/PAUSE-NOW" ] && [ -f "$NIGHT/current.pid" ]; then
      kill -- -"$(cat "$NIGHT/current.pid")" 2> /dev/null && log "PAUSE-NOW: stopped the current run"
    fi
    n=$((n + 1))
    if [ $((n % 60)) -eq 0 ] && ! dry; then
      # Copy of the data on the thinkpad, so a failing disk here loses nothing.
      rsync -a -e "ssh -o BatchMode=yes -o ConnectTimeout=10" "$NIGHT/" \
        "krapp@192.168.1.45:llm-night-backup/$(basename "$NIGHT")/" >> "$NIGHT/backup.log" 2>&1 ||
        echo "$(date '+%F %T') backup failed" >> "$NIGHT/backup.log"
    fi
    sleep 60
  done
}

timers() {
  if dry; then echo "DRY timers $1"; return; fi
  systemctl --user "$1" claude-update.timer 2>> "$NIGHT/overnight.log"
  sudo -n llm-diag optimise-timer "$1" 2>> "$NIGHT/overnight.log" || log "could not $1 nix-optimise.timer"
}

cleanup() {
  kill "$STATUS_PID" 2> /dev/null
  unload_all
  [ -f "$NIGHT/proxy.pid" ] && kill "$(cat "$NIGHT/proxy.pid")" 2> /dev/null
  timers start
  echo "stop $(date -Iseconds) claude $(claude --version 2> /dev/null | head -1)" >> "$NIGHT/versions.txt"
  log "orchestrator stopped"
}
status_loop &
STATUS_PID=$!
trap cleanup EXIT
trap 'exit 130' INT TERM
timers stop

# --- the queue ---------------------------------------------------------------
# Control arm: a fixed configuration on fixed tasks at the start, every 8 h
# and at the end, to see drift over the night (temperature, VRAM
# fragmentation, background processes).
control() {
  local tag=$1
  [ -f "$NIGHT/steps/control-$tag.done" ] && return 0
  # A test night (a short queue to try the orchestrator) has no control arm.
  [ -f "$NIGHT/no-control" ] && return 0
  STEP=control-$tag
  echo "$STEP" > "$NIGHT/current-step"
  ARMS=("base||-x --settings -x {\"outputStyle\":\"default\"}")
  local -a sets=("$NIGHT/control-tasks")
  if [ ! -d "$NIGHT/control-tasks" ]; then
    mkdir -p "$NIGHT/control-tasks"
    for t in c-0687493 c-29aaf4a host-diff; do ln -sfn "$PUB_TASKS/$t" "$NIGHT/control-tasks/$t"; done
    ln -sfn "$LECTOR_TASKS/lector-next" "$NIGHT/control-tasks/lector-next"
    ln -sfn "$LECTOR_TASKS/profiles" "$NIGHT/control-tasks/profiles"
  fi
  compare qwen4 1 "${sets[@]}" && ! dry && touch "$NIGHT/steps/control-$tag.done"
  date +%s > "$NIGHT/last-control"
}

step_attempts() { cat "$NIGHT/steps/$1.attempts" 2> /dev/null || echo 0; }

next_step() {
  # First step not done, under 3 attempts, whose requirements hold; steps
  # with attempts go after the ones never tried.
  local f name best="" besta=99 a
  for f in "$NIGHT"/queue/*.sh; do
    [ -f "$f" ] || continue
    name=$(basename "$f" .sh)
    [ -f "$NIGHT/steps/$name.done" ] && continue
    dry && [ -f "$NIGHT/steps/$name.dry" ] && continue
    a=$(step_attempts "$name")
    [ "$a" -ge 3 ] && continue
    (. "$f" && requires) > /dev/null 2>&1 || continue
    if [ "$a" -lt "$besta" ]; then best=$f; besta=$a; fi
  done
  echo "$best"
}

pending() {
  local f name
  for f in "$NIGHT"/queue/*.sh; do
    [ -f "$f" ] || continue
    name=$(basename "$f" .sh)
    [ -f "$NIGHT/steps/$name.done" ] && continue
    dry && [ -f "$NIGHT/steps/$name.dry" ] && continue
    [ "$(step_attempts "$name")" -ge 3 ] && continue
    echo "$name"
  done
}

control start
while :; do
  if [ $(($(date +%s) - $(cat "$NIGHT/last-control" 2> /dev/null || echo 0))) -gt 28800 ]; then
    control "$(date +%Y%m%d-%H%M)"
  fi
  f=$(next_step)
  if [ -z "$f" ]; then
    if [ -z "$(pending)" ]; then break; fi
    echo "waiting for requirements: $(pending | tr '\n' ' ')" > "$NIGHT/waiting"
    dry && { cat "$NIGHT/waiting"; break; }
    sleep 300
    continue
  fi
  rm -f "$NIGHT/waiting"
  name=$(basename "$f" .sh)
  STEP=$name
  echo "$name" > "$NIGHT/current-step"
  log "step $name: start (attempt $(($(step_attempts "$name") + 1)))"
  unload_all
  dry || wait_vram_idle || true
  check_resources
  if dry; then
    (. "$f" && run)
    touch "$NIGHT/steps/$name.dry"
    continue
  fi
  if (. "$f" && run) >> "$NIGHT/steps/$name.log" 2>&1; then
    touch "$NIGHT/steps/$name.done"
    log "step $name: done"
  else
    echo $(($(step_attempts "$name") + 1)) > "$NIGHT/steps/$name.attempts"
    log "step $name: failed (attempt $(step_attempts "$name")), see steps/$name.log"
  fi
  unload_all
  "$EVAL/overnight-report.py" "$NIGHT" > /dev/null 2>&1 || log "report failed"
done
control end
"$EVAL/overnight-report.py" "$NIGHT" > /dev/null 2>&1 || log "report failed"
log "queue finished"
dry || rm -f "$CURRENT_LINK"
