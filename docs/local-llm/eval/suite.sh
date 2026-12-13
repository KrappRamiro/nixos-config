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
#   docs/local-llm/eval/suite.sh -m qwen4 -r 3 -l q4-128k
#   docs/local-llm/eval/suite.sh -m qwen4 -m gpt-oss -r 3 -t t1 -t t3
#
# -m MODEL   model or alias served by llama-swap (repeatable, required)
# -r REPS    runs per task and model (default 3)
# -t ID      only this task (repeatable; default all of tasks/)
# -l LABEL   free text saved in each row, to tell configurations apart
#            (for example "q4-96k-medium"); default "default". The
#            server column already records the real flags.
# -p REP     only repetition number REP (repeatable), so a caller can
#            interleave arms: A and B for rep 1, then B and A for rep 2
# -x ARG     extra argument for claude-local (repeatable, passed through
#            claude-local-task -x), for example a system prompt file
# -e K=V     extra environment variable for claude-local (repeatable), for
#            example CLAUDE_LOCAL_URL=http://127.0.0.1:5899
# -R         resume: skip runs that already have a row (same label, model,
#            task and rep) in results.csv
#
# Runs that never started (server unreachable, no run folder) get no row.
# After 3 of them in a row the suite stops with exit code 10, so a dead
# server does not fill results.csv with empty rows; rerun with -R.
#
# EVAL_TIMEOUT (minutes) overrides every task's own time limit.
#
# Runs are grouped by model so llama-swap loads each model once. Several
# hours for a full suite: start it in the background, under nohup or tmux.
# Read the results with report.sh.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
MODELS=(); IDS=(); REPS=3; LABEL=default; ONLY=(); XARGS=(); RESUME=0
while getopts "m:r:t:l:p:x:e:R" o; do
  case $o in
    m) MODELS+=("$OPTARG") ;;
    r) REPS=$OPTARG ;;
    t) IDS+=("$OPTARG") ;;
    l) LABEL=$OPTARG ;;
    p) ONLY+=("$OPTARG") ;;
    x) XARGS+=(-x "$OPTARG") ;;
    e) XARGS+=(-e "$OPTARG") ;;
    R) RESUME=1 ;;
    *) sed -n '2,32p' "$0"; exit 2 ;;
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
DEAD=0
REPLIST=$(seq "$REPS")
[ ${#ONLY[@]} -gt 0 ] && REPLIST=${ONLY[*]}
echo "suite: ${MODELS[*]} x ${#IDS[@]} tasks x $REPS, label $LABEL, log $LOG"

for m in "${MODELS[@]}"; do
  for id in "${IDS[@]}"; do
    T=$TASKS_DIR/$id; J=$T/task.json
    kind=$(jq -r .kind "$J"); base=$(jq -r .base "$J"); repo=$(task_repo "$J")
    B=$CACHE/bases/$(basename "$repo")-$base
    [ -d "$B/.git" ] || clone_at "$repo" "$base" "$B" >> "$LOG" 2>&1
    args=(-m "$m" -t "${EVAL_TIMEOUT:-$(jq -r '.timeout // 40' "$J")}" -f "$T/brief.md")
    if [ "$kind" = research ]; then
      args+=(-r)
    else
      if [ "$repo" = "$SELF_REPO" ] && [ -f "$repo/.machine-name" ]; then
        cp "$repo/.machine-name" "$B/" && args+=(-c .machine-name)
      fi
      allow=$(jq -r '.allow // "Bash(just check:*),Bash(just fmt:*)"' "$J")
      [ -n "$allow" ] && args+=(-a "$allow")
    fi
    for rep in $REPLIST; do
      if [ "$RESUME" -eq 1 ] && jq -Rre --arg l "$LABEL" --arg m "$m" --arg id "$id" --arg rep "$rep" \
        'split(",") | map(ltrimstr("\"") | rtrimstr("\"")) | select(.[1] == $l and .[2] == $m and .[3] == $id and .[4] == $rep)' \
        "$CSV" > /dev/null 2>&1; then
        continue
      fi
      out=$CACHE/last-run.txt
      (cd "$B" && claude-local-task "${args[@]}" "${XARGS[@]}" -n "$id-$m-$rep") > "$out" 2>&1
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
        # Never started: no row. Three in a row means the server is gone.
        DEAD=$((DEAD + 1))
        echo "$(date +%H:%M) $m $id #$rep: did not start (exit $code)"
        if [ "$DEAD" -ge 3 ]; then
          echo "suite: 3 runs in a row did not start, stopping" >&2
          exit 10
        fi
        continue
      fi
      DEAD=0
      row=$(jq -r --arg t "$(date -Iseconds)" --arg l "$LABEL" --arg m "$m" --arg id "$id" \
        --arg rep "$rep" --arg meta "$meta" --arg code "$code" --arg run "$run" --arg c "$COMMIT" --arg s "$server" \
        '[$t, $l, $m, $id, $rep, .pass, .score, ($meta | split(",") | .[]), $code, .detail, $run, $c, $s] | @csv' <<< "$g")
      echo "$row" >> "$CSV"
      echo "$(date +%H:%M) $m $id #$rep: $(jq -r '"\(.pass) \(.detail)"' <<< "$g")"
    done
  done
done
