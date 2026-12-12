#!/usr/bin/env bash
# Unattended test of a new placement (context size and expert layers in
# RAM), all under one monitor.py with the VRAM watchdog:
#   1. ctx-test.sh: a 25k-token prompt, peak VRAM against the 1.5 GB margin.
#      If it fails and a fallback is given, the fallback is tested instead.
#   2. One long agent task (LONG_TASK) against that server on port 5899,
#      to see VRAM growth, RAM and speed over 40 minutes of real use.
#   3. The eval suite (REPS runs per task) against the same server.
# The server is stopped at the end; llama-swap loads its own config again
# on the next request.
#
#   docs/local-llm/eval/night.sh MODEL CTX NCMOE [FALLBACK_CTX FALLBACK_NCMOE]
#   LONG_TASK=idle-minutes REPS=1 docs/local-llm/eval/night.sh qwen4-35b-a3b 204800 32 131072 28
#
# Tasks outside this repository (private code) are chosen with the usual
# variables, so their names never enter this file: EVAL_TASKS (tasks),
# EVAL_DATA (results) and EVAL_CACHE. LONG_TASK is a task id from
# EVAL_TASKS (default idle-minutes, short; pick a 40-minute one). SKIP_SUITE=1
# stops after step 2. Read the results with summary.py on the monitor
# folder and report.sh (BY=server).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
MODEL=${1:?usage: night.sh MODEL CTX NCMOE [FALLBACK_CTX FALLBACK_NCMOE]}
CTX=${2:?CTX}; NC=${3:?NCMOE}; FCTX=${4:-}; FNC=${5:-}
LONG_TASK=${LONG_TASK:-idle-minutes}
REPS=${REPS:-1}
OUT=$DATA/night/$(date +%Y%m%d-%H%M%S)-$MODEL
mkdir -p "$OUT"
exec > >(tee -a "$OUT/night.log") 2>&1
echo "night: $MODEL ctx $CTX nc $NC (fallback ${FCTX:-none} ${FNC:-}), long task $LONG_TASK, reps $REPS, $(repo_commit)"

try() {
  KEEP=1 OUT=$OUT/ctx-$1-nc$2 "$EVAL_DIR/ctx-test.sh" "$MODEL" "$1" "$2"
}
if try "$CTX" "$NC"; then
  C=$OUT/ctx-$CTX-nc$NC
elif [ $? -eq 3 ] && [ -n "$FCTX" ] && try "$FCTX" "$FNC"; then
  C=$OUT/ctx-$FCTX-nc$FNC
else
  echo "night: no placement passed the VRAM margin, stopping"
  exit 1
fi
SPID=$(cat "$C/server.pid")
trap 'kill "$SPID" 2> /dev/null' EXIT
echo "night: using $(head -1 "$C/verdict.txt"), server $SPID"

run_suite() {
  CLAUDE_LOCAL_URL=http://127.0.0.1:5899 "$EVAL_DIR/suite.sh" -m "$MODEL" -r "$1" -l "night-$(basename "$C")" "${@:2}"
}
export -f run_suite
export C MODEL EVAL_DIR
STEPS="run_suite 1 -t $LONG_TASK"
[ "${SKIP_SUITE:-0}" = 1 ] || STEPS="$STEPS && run_suite $REPS"
"$EVAL_DIR/monitor.py" -o "$OUT/monitor" -l "night-$(basename "$C")" --server-log "$C/server.log" -- bash -c "$STEPS"
echo "night: done $(date)"
"$EVAL_DIR/summary.py" "$OUT/monitor"
