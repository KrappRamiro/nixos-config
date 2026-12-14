#!/usr/bin/env bash
# night.sh [REPS] [TASK...]: an on-demand Harbor night with the base arm.
#   1. rebuilds env.nix (follows Claude Code updates) and ports the tasks;
#   2. validates each task: oracle must score 1 and nop 0, or it is skipped;
#   3. starts bridge.sh and runs the base arm (run.sh) REPS times (default 3)
#      on the validated tasks, one job per night.
# Default tasks: every exec/drv task in eval/tasks. Writes night.log, and the
# jobs and proxy logs, under $HARBOR/nights/<date>. Launch it detached:
#   systemd-run --user -u llm-harbor-night -E PATH="$PATH" docs/local-llm/eval/harbor/night.sh
# and stop it with `systemctl --user stop llm-harbor-night`.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eval_dir=$(dirname "$here")
repo=$(git -C "$here" rev-parse --show-toplevel)
export HARBOR=${HARBOR:-$HOME/.local/share/local-llm-eval/harbor}
reps=${1:-3}; shift || true
night=$HARBOR/nights/$(date +%Y%m%d-%H%M)
mkdir -p "$night"
log() { echo "$(date '+%F %T') $*" | tee -a "$night/night.log"; }
harbor() { (cd "$HARBOR" && uvx --from harbor==0.28.0 harbor "$@"); }
reward() { cat "$HARBOR/jobs/$1"/*/verifier/reward.txt 2> /dev/null | head -1; }

# The GPU serves one test at a time.
if systemctl --user is-active -q llm-overnight; then
  log "llm-overnight is running; stop it first"; exit 1
fi
# A Claude Code update or a store optimisation mid-night changes what is
# measured or slows it down: hold both timers, as overnight.sh does.
timers() {
  systemctl --user "$1" claude-update.timer
  sudo -n llm-diag optimise-timer "$1" || log "could not $1 nix-optimise.timer"
}
timers stop
bridge=
trap 'timers start; [ -n "$bridge" ] && kill "$bridge" 2> /dev/null' EXIT INT TERM

if [ $# -gt 0 ]; then
  tasks=("$@")
else
  mapfile -t tasks < <(for j in "$eval_dir"/tasks/*/task.json; do
    [ "$(jq -r '"\(.kind)/\(.grader)"' "$j")" = exec/drv ] && basename "$(dirname "$j")"
  done)
fi
log "night $night: ${#tasks[@]} tasks, $reps reps, repo $(git -C "$repo" rev-parse --short HEAD)"

nix build --impure -f "$here/env.nix" -o "$HARBOR/env" || { log "env build failed"; exit 1; }
log "env $(readlink "$HARBOR/env"), claude $("$HARBOR/env/bin/claude" --version)"
"$here/mktask.sh" "${tasks[@]}" >> "$night/night.log" 2>&1 || { log "mktask failed"; exit 1; }

stamp=$(basename "$night")
ok=()
for t in "${tasks[@]}"; do
  harbor run -p "tasks/$t" -a oracle -o jobs --job-name "$stamp-oracle-$t" -n 1 > /dev/null 2>&1
  harbor run -p "tasks/$t" -a nop -o jobs --job-name "$stamp-nop-$t" -n 1 > /dev/null 2>&1
  o=$(reward "$stamp-oracle-$t"); n=$(reward "$stamp-nop-$t")
  if [ "$o" = 1 ] && [ "$n" = 0 ]; then ok+=("$t"); log "valid $t"; else log "SKIP $t (oracle=$o nop=$n)"; fi
done
[ ${#ok[@]} -gt 0 ] || { log "no valid tasks"; exit 1; }

"$here/bridge.sh" http://127.0.0.1:8091 "$night/proxy" >> "$night/night.log" 2>&1 &
bridge=$!
sleep 5
log "base arm: ${ok[*]}"
for t in "${ok[@]}"; do
  "$here/run.sh" "$stamp-base-$t" -p "$HARBOR/tasks/$t" -k "$reps" >> "$night/night.log" 2>&1
  log "base $t: rewards $(cat "$HARBOR/jobs/$stamp-base-$t"/*/verifier/reward.txt 2> /dev/null | tr '\n' ' ')"
done
log "done"
