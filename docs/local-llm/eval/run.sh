#!/usr/bin/env bash
# Runs the three eval tasks (t1.md, t2.md, t3.md) for each model given, one
# after another, through claude-local-task and llama-swap.
#
#   docs/local-llm/eval/run.sh qwen3.8-27b qwen3.6-35b-a3b
#
# Results go to $OUT (default ~/.cache/local-llm-eval/<date-time>): one
# out-<task>-<model>.txt per run and done.txt with exit codes. Start
# monitor.sh with the same OUT to sample resource use at the same time.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(git -C "$HERE" rev-parse --show-toplevel)
OUT=${OUT:-$HOME/.cache/local-llm-eval/$(date +%Y%m%d-%H%M)}
mkdir -p "$OUT"
cd "$REPO" || exit 1
for m in "$@"; do
  claude-local-task -m "$m" -n "t1-$m" -t 40 -c .machine-name \
    -a 'Bash(just check:*),Bash(just fmt:*)' -f "$HERE/t1.md" > "$OUT/out-t1-$m.txt" 2>&1
  echo "t1 $m exit=$?" >> "$OUT/done.txt"
  claude-local-task -r -m "$m" -n "t2-$m" -t 40 -f "$HERE/t2.md" > "$OUT/out-t2-$m.txt" 2>&1
  echo "t2 $m exit=$?" >> "$OUT/done.txt"
  claude-local-task -r -m "$m" -n "t3-$m" -t 40 -f "$HERE/t3.md" > "$OUT/out-t3-$m.txt" 2>&1
  echo "t3 $m exit=$?" >> "$OUT/done.txt"
done
echo ALLDONE >> "$OUT/done.txt"
echo "$OUT"
