#!/usr/bin/env bash
# Runs the eval suite: every task in tasks/ (or in $EVAL_TASKS, or only the
# ones given with -t), for every model, REPS times, through
# claude-local-task and llama-swap.
# Each run is graded right away (grade.sh) and appended as one row to
# $EVAL_DATA/results.csv (default ~/.local/share/local-llm-eval/results).
# Each row records the repository commit and the llama-server that served
# the run (column server, an id whose flags, model and llama.cpp version are
# in $EVAL_DATA/servers.jsonl), and the run folder is copied to
# $EVAL_DATA/runs/ so it outlives ~/.cache. Wrap the suite in monitor.py to
# record resources and per-request speed.
#
#   docs/local-llm/eval/suite.sh -m qwen3.8-27b -r 3 -l q4-96k-medium
#   docs/local-llm/eval/suite.sh -m qwen3.8-27b -m qwen3.6-35b-a3b -r 3 -t t1 -t t3
#
# -m MODEL   model or alias served by llama-swap (repeatable, required)
# -r REPS    runs per task and model (default 3)
# -t ID      only this task (repeatable; default all of tasks/)
# -l LABEL   free text saved in each row, to tell configurations apart
#            (for example "q4-96k-medium"); default "default". The
#            server column already records the real flags.
#
# Runs are grouped by model so llama-swap loads each model once. Several
# hours for a full suite: start it in the background, under nohup or tmux.
# Read the results with report.sh.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
MODELS=(); IDS=(); REPS=3; LABEL=default
while getopts "m:r:t:l:" o; do
  case $o in
    m) MODELS+=("$OPTARG") ;;
    r) REPS=$OPTARG ;;
    t) IDS+=("$OPTARG") ;;
    l) LABEL=$OPTARG ;;
    *) sed -n '2,20p' "$0"; exit 2 ;;
  esac
done
[ ${#MODELS[@]} -gt 0 ] || { echo "need at least one -m MODEL" >&2; exit 2; }
if [ ${#IDS[@]} -eq 0 ]; then
  for d in "$TASKS_DIR"/*/; do [ -f "$d/task.json" ] && IDS+=("$(basename "$d")"); done
fi
CSV=$DATA/results.csv
[ -s "$CSV" ] || echo "time,label,model,task,rep,pass,score,seconds,turns,out_tokens,exit,detail,run_dir,commit,server" > "$CSV"
LOG=$DATA/suite-$(date +%Y%m%d-%H%M%S).log
COMMIT=$(repo_commit)
echo "suite: ${MODELS[*]} x ${#IDS[@]} tasks x $REPS, label $LABEL, log $LOG"

for m in "${MODELS[@]}"; do
  for id in "${IDS[@]}"; do
    T=$TASKS_DIR/$id; J=$T/task.json
    kind=$(jq -r .kind "$J"); base=$(jq -r .base "$J"); repo=$(task_repo "$J")
    B=$CACHE/bases/$(basename "$repo")-$base
    [ -d "$B/.git" ] || clone_at "$repo" "$base" "$B" >> "$LOG" 2>&1
    args=(-m "$m" -t "$(jq -r '.timeout // 40' "$J")" -f "$T/brief.md")
    if [ "$kind" = research ]; then
      args+=(-r)
    else
      if [ "$repo" = "$SELF_REPO" ] && [ -f "$repo/.machine-name" ]; then
        cp "$repo/.machine-name" "$B/" && args+=(-c .machine-name)
      fi
      allow=$(jq -r '.allow // "Bash(just check:*),Bash(just fmt:*)"' "$J")
      [ -n "$allow" ] && args+=(-a "$allow")
    fi
    for rep in $(seq "$REPS"); do
      out=$CACHE/last-run.txt
      (cd "$B" && claude-local-task "${args[@]}" -n "$id-$m-$rep") > "$out" 2>&1
      code=$?
      cat "$out" >> "$LOG"
      run=$(grep -oE '/[^ ]*/claude-local-task/[^/ ]+' "$out" | head -1)
      # The server that answered (llama-swap keeps it loaded after the run).
      snap=$("$EVAL_DIR/monitor.py" --snapshot 2> /dev/null || true)
      server=""
      [ -n "$snap" ] && server=$(jq -r '.id' <<< "$snap")
      if [ -n "$server" ] && ! grep -q "\"id\": \"$server\"" "$DATA/servers.jsonl" 2> /dev/null; then
        echo "$snap" >> "$DATA/servers.jsonl"
      fi
      if [ -n "$run" ] && [ -d "$run" ]; then
        mkdir -p "$DATA/runs"
        cp -r "$run" "$DATA/runs/" && run=$DATA/runs/$(basename "$run")
      fi
      if [ -n "$run" ] && [ -f "$run/agent.json" ]; then
        # A run killed by its time limit leaves an empty agent.json.
        meta=$(jq -r '[(.duration_ms / 1000 | round), .num_turns, .usage.output_tokens] | @csv' "$run/agent.json" 2> /dev/null)
        [ -n "$meta" ] || meta=",,"
        g=$("$EVAL_DIR/grade.sh" "$T" "$run")
      else
        meta=",,"; g='{"pass":false,"score":0,"detail":"no run folder"}'
      fi
      row=$(jq -r --arg t "$(date -Iseconds)" --arg l "$LABEL" --arg m "$m" --arg id "$id" \
        --arg rep "$rep" --arg meta "$meta" --arg code "$code" --arg run "$run" --arg c "$COMMIT" --arg s "$server" \
        '[$t, $l, $m, $id, $rep, .pass, .score, ($meta | split(",") | .[]), $code, .detail, $run, $c, $s] | @csv' <<< "$g")
      echo "$row" >> "$CSV"
      echo "$(date +%H:%M) $m $id #$rep: $(jq -r '"\(.pass) \(.detail)"' <<< "$g")"
    done
  done
done
