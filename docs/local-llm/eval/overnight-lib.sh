# Helpers for overnight.sh and its queue steps. Source it; do not run it.
# NIGHT (the night's folder) must be set first.
# shellcheck shell=bash

: "${NIGHT:?set NIGHT to the night folder}"
export EVAL_DATA=$NIGHT/data
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

KEY=$(cat /var/lib/llama-models/api-key)
SWAP=http://127.0.0.1:8091
OWN_PORT=5899
OWN=http://127.0.0.1:$OWN_PORT
PROXY_PORT=5890
PROXY=http://127.0.0.1:$PROXY_PORT
# shellcheck disable=SC2034 # used by the step files
PUB_TASKS=$EVAL_DIR/tasks
LECTOR_TASKS=$HOME/.local/share/local-llm-eval/lector
WORK_TASKS=$HOME/.local/share/local-llm-eval/work
VRAM_IDLE_MIB=${VRAM_IDLE_MIB:-1200}
MIN_DISK_GB=5
# Every run gets this time limit (minutes): with a short limit a slow run
# counts as failed and biases exactly the comparison that matters.
export EVAL_TIMEOUT=${EVAL_TIMEOUT:-60}
mkdir -p "$NIGHT"/{steps,servers,monitor,proxy,data}

log() { echo "$(date '+%F %T') $*" | tee -a "$NIGHT/overnight.log" >&2; }
dry() { [ "${DRY_RUN:-0}" = 1 ]; }

# VRAM in use on the RX 9070 (PCI ID 0x7550), MiB.
vram_used() {
  local d
  for d in /sys/class/drm/card*/device; do
    if [ "$(cat "$d/device" 2> /dev/null)" = 0x7550 ]; then
      echo $(($(cat "$d/mem_info_vram_used") / 1048576))
      return
    fi
  done
  echo 0
}
mem_avail_gb() { awk '/MemAvailable/ { printf "%.1f", $2 / 1048576 }' /proc/meminfo; }
disk_free_gb() { df -BG --output=avail / | tail -1 | tr -dc 0-9; }

# --- servers -----------------------------------------------------------

stop_monitor() {
  if [ -f "$NIGHT/monitor.pid" ]; then
    kill "$(cat "$NIGHT/monitor.pid")" 2> /dev/null
    rm -f "$NIGHT/monitor.pid"
    sleep 2
  fi
}

stop_own() {
  stop_monitor
  if [ -f "$NIGHT/own.pid" ]; then
    local p
    p=$(cat "$NIGHT/own.pid")
    kill "$p" 2> /dev/null
    for _ in $(seq 60); do kill -0 "$p" 2> /dev/null || break; sleep 1; done
    kill -9 "$p" 2> /dev/null
    rm -f "$NIGHT/own.pid" "$NIGHT/own.name"
  fi
}

unload_all() {
  dry && return 0
  stop_own
  curl -s -m 30 -H "Authorization: Bearer $KEY" "$SWAP/unload" > /dev/null
}

# Waits until the GPU holds no model (VRAM under VRAM_IDLE_MIB for three
# reads in a row), up to 10 minutes.
wait_vram_idle() {
  local ok=0
  for _ in $(seq 300); do
    if [ "$(vram_used)" -lt "$VRAM_IDLE_MIB" ]; then
      ok=$((ok + 1))
      [ "$ok" -ge 3 ] && return 0
    else
      ok=0
    fi
    sleep 2
  done
  log "VRAM still at $(vram_used) MiB after 10 minutes"
  return 1
}

# Pauses while the disk is short, warns when RAM is short with nothing loaded.
check_resources() {
  while [ "$(disk_free_gb)" -lt "$MIN_DISK_GB" ]; do
    echo "waiting: disk free $(disk_free_gb) GB < $MIN_DISK_GB" > "$NIGHT/waiting"
    log "disk free $(disk_free_gb) GB, waiting"
    sleep 600
  done
  rm -f "$NIGHT/waiting"
  local m
  m=$(mem_avail_gb)
  if [ "${m%.*}" -lt 20 ]; then
    log "RAM available ${m} GB with no model loaded (the model needs 20 to 24)"
  fi
}

# PAUSE: finish the current run, then wait. PAUSE-NOW: the status loop
# kills the current run (it is repeated after the pause).
pause_point() {
  if [ -e "$NIGHT/PAUSE" ] || [ -e "$NIGHT/PAUSE-NOW" ]; then
    log "paused"
    unload_all
    while [ -e "$NIGHT/PAUSE" ] || [ -e "$NIGHT/PAUSE-NOW" ]; do sleep 30; done
    log "resumed"
    return 1
  fi
  return 0
}

# start_own NAME MODEL [FLAG VALUE ...]: our own llama-server on OWN_PORT
# with the deployed flags of MODEL plus the overrides (llama_args.py
# syntax), under its own monitor. Restarting clears the prompt cache.
start_own() {
  local name=$1 model=$2
  shift 2
  local -a cmd
  mapfile -t cmd < <("$EVAL_DIR/llama_args.py" "$model" --port "$OWN_PORT" -- --alias "$model" "$@")
  [ ${#cmd[@]} -gt 0 ] || { log "llama_args.py failed for $model $*"; return 1; }
  if dry; then echo "DRY start_own $name: ${cmd[*]}"; return 0; fi
  unload_all
  wait_vram_idle || true
  check_resources
  local slog
  slog=$NIGHT/servers/$(date +%Y%m%d-%H%M%S)-$name.log
  printf '%s\n' "${cmd[*]}" > "${slog%.log}.cmd"
  systemd-run --user --scope -q --unit="llm-night-own-$name-$$-$RANDOM" -- "${cmd[@]}" > "$slog" 2>&1 &
  echo $! > "$NIGHT/own.pid"
  echo "$name" > "$NIGHT/own.name"
  "$EVAL_DIR/monitor.py" -o "$NIGHT/monitor/$(basename "${slog%.log}")" -l "$name" --server-log "$slog" > /dev/null 2>&1 &
  echo $! > "$NIGHT/monitor.pid"
  for _ in $(seq 300); do
    curl -sf -m 5 "$OWN/health" > /dev/null && return 0
    kill -0 "$(cat "$NIGHT/own.pid")" 2> /dev/null || break
    sleep 2
  done
  log "server $name did not start, see $slog"
  return 1
}

# Points the logging proxy at TARGET (restarts it when the target changes).
ensure_proxy() {
  local target=$1
  if [ -f "$NIGHT/proxy.pid" ] && kill -0 "$(cat "$NIGHT/proxy.pid")" 2> /dev/null &&
    [ "$(cat "$NIGHT/proxy.target" 2> /dev/null)" = "$target" ]; then
    return 0
  fi
  [ -f "$NIGHT/proxy.pid" ] && kill "$(cat "$NIGHT/proxy.pid")" 2> /dev/null
  sleep 1
  python3 -I "$EVAL_DIR/log-proxy.py" "$PROXY_PORT" "$target" "$NIGHT/proxy" >> "$NIGHT/proxy.err" 2>&1 &
  echo $! > "$NIGHT/proxy.pid"
  echo "$target" > "$NIGHT/proxy.target"
  sleep 1
}

own_healthy() { curl -sf -m 10 "$OWN/health" > /dev/null; }

# --- runs ----------------------------------------------------------------

# run_one LABEL MODEL TASKS_DIR TASK REP [suite -x/-e args...]: one run of
# one task through the proxy to our own server, appended to the night's
# results.csv. Returns 0 when its row is in results.csv (pass or fail), 1
# when it never started or was stopped (PAUSE-NOW): it has to run again.
run_one() {
  local label=$1 model=$2 tasks=$3 task=$4 rep=$5
  shift 5
  if dry; then echo "DRY run $label $model $(basename "$tasks")/$task #$rep $*"; return 0; fi
  echo "$label $task #$rep" > "$NIGHT/current-run"
  ensure_proxy "$OWN"
  local out
  out=$(EVAL_TASKS=$tasks setsid "$EVAL_DIR/suite.sh" -m "$model" -t "$task" -p "$rep" -l "$label" -R \
    -e "CLAUDE_LOCAL_URL=$PROXY" "$@" 2>&1 & echo $! > "$NIGHT/current.pid"; wait)
  rm -f "$NIGHT/current.pid"
  echo "$out" >> "$NIGHT/runs.log"
  already "$label" "$model" "$task" "$rep"
}

paused() { [ -e "$NIGHT/PAUSE" ] || [ -e "$NIGHT/PAUSE-NOW" ]; }

# ARMS: one entry per arm, "name|server flags|suite args", set by a step.
# compare MODEL REPS TASKSET...: every arm on every task of each TASKSET
# (a folder of tasks), REPS times. Arms that need their own server are
# grouped per repetition, in alternating order (AB, BA, ...), and the
# server restarts at every arm switch so no arm inherits another's cache.
# A run that never starts restarts the server and is retried (3 times per
# run); after 3 failed restarts the step fails and goes to the end of the
# queue (it resumes from the first missing run, see suite.sh -R).
compare() {
  local model=$1 reps=$2
  shift 2
  local -a sets=("$@") order
  local rep i a name sflags sargs set t tries
  for rep in $(seq "$reps"); do
    order=()
    for i in "${!ARMS[@]}"; do order+=("$i"); done
    if [ $((rep % 2)) -eq 0 ]; then
      local -a rev=()
      for ((i = ${#order[@]} - 1; i >= 0; i--)); do rev+=("${order[$i]}"); done
      order=("${rev[@]}")
    fi
    for a in "${order[@]}"; do
      IFS='|' read -r name sflags sargs <<< "${ARMS[$a]}"
      local -a sf=() sa=()
      read -r -a sf <<< "$sflags"
      read -r -a sa <<< "$sargs"
      started=0
      for set in "${sets[@]}"; do
        for t in $(tasks_in "$set"); do
          # Already graded (resume): skip without starting a server.
          already "$STEP-$name" "$model" "$t" "$rep" && continue
          tries=0
          while :; do
            pause_point || started=0
            if [ "$started" = 0 ]; then
              start_own "$STEP-$name" "$model" "${sf[@]}" || { tries=$((tries + 1)); [ "$tries" -ge 3 ] && return 1; continue; }
              started=1
            fi
            if ! dry && ! own_healthy; then
              log "server unhealthy before $name $t #$rep"
              started=0; tries=$((tries + 1)); [ "$tries" -ge 3 ] && return 1; continue
            fi
            if run_one "$STEP-$name" "$model" "$set" "$t" "$rep" "${sa[@]}"; then
              break
            fi
            # Stopped by PAUSE-NOW: run it again after the pause, no retry used.
            paused && continue
            log "run did not start: $name $t #$rep"
            started=0; tries=$((tries + 1)); [ "$tries" -ge 3 ] && return 1
          done
        done
      done
      stop_own
    done
  done
  # Done only when every run has its row.
  dry && return 0
  local missing=0
  for rep in $(seq "$reps"); do
    for a in "${ARMS[@]}"; do
      for set in "${sets[@]}"; do
        for t in $(tasks_in "$set"); do
          already "$STEP-${a%%|*}" "$model" "$t" "$rep" || missing=$((missing + 1))
        done
      done
    done
  done
  [ "$missing" -eq 0 ] || { log "$STEP: $missing runs missing"; return 1; }
}

tasks_in() {
  local d
  for d in "$1"/*/; do [ -f "$d/task.json" ] && basename "$d"; done
}

# already LABEL MODEL TASK REP: true if results.csv has that run.
already() {
  [ -s "$DATA/results.csv" ] || return 1
  jq -Rre --arg l "$1" --arg m "$2" --arg id "$3" --arg rep "$4" \
    'split(",") | map(ltrimstr("\"") | rtrimstr("\"")) | select(.[1] == $l and .[2] == $m and .[3] == $id and .[4] == $rep)' \
    "$DATA/results.csv" > /dev/null 2>&1
}
