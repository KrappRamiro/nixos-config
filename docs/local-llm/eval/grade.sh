#!/usr/bin/env bash
# Grades one finished claude-local-task run against its task.
#
#   docs/local-llm/eval/grade.sh TASK_DIR RUN_DIR
#
# RUN_DIR is the folder claude-local-task printed (it holds changes.patch or
# report.md). Prints one JSON object: {"pass": bool, "score": 0..1,
# "detail": "..."}. Graders, chosen by "grader" in task.json:
#   facts  every regex in "facts" matches report.md, none in "forbid" does
#   json   the last ```json block of report.md equals "expect_json", with
#          every array compared as a sorted set
#   check  the patch applies to "base" and `just check` passes; regexes in
#          "patch_facts" must match the patch
#   drv    the patch applies to "base" and every output in "expect_drv"
#          evaluates to the same drvPath, or to one that drv-equiv.py finds
#          equivalent (comments in generated text, the flake's own store
#          path); score = share that match
#   tests  the patch applies to "base"; the commit's "test_files" are put
#          on top (so the agent cannot change them) and must pass, run with
#          the task's profile (see mktask-tests.sh). With "overlay": true
#          the test files come from the task's overlay/ folder instead of
#          the commit (tests written for the eval, not in the repository)
# Any grader: a regex in "forbid_read" that matches a tool call in the run's
# stream.jsonl fails the run (for example a file that did not exist at the
# task's base commit but does in the real checkout, which the agent can
# read by absolute path).
set -uo pipefail

. "$(dirname "$0")/lib.sh"
T=$1; R=$2
J=$T/task.json
REPO=$(task_repo "$J")
grader=$(jq -r .grader "$J")
out() { jq -cn --argjson p "$1" --argjson s "$2" --arg d "$3" '{pass: $p, score: $s, detail: $d}'; exit 0; }

if [ -f "$R/stream.jsonl" ]; then
  while read -r re; do
    [ -n "$re" ] || continue
    if jq -c '.event | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | .input' "$R/stream.jsonl" 2> /dev/null |
      grep -qE -- "$re"; then
      out false 0 "read a forbidden path: $re"
    fi
  done < <(jq -r '.forbid_read // [] | .[]' "$J")
fi

case $grader in
  facts | json)
    rep=$R/report.md
    [ -s "$rep" ] || out false 0 "no report"
    ;;
  check | drv | tests)
    patch=$R/changes.patch
    [ -s "$patch" ] || out false 0 "no patch"
    W=$CACHE/grade-$$
    clone_at "$REPO" "$(jq -r .base "$J")" "$W"
    trap 'rm -rf "$W"' EXIT
    git -C "$W" apply "$patch" 2> /dev/null || out false 0 "patch does not apply"
    git -C "$W" add -A
    ;;
esac

case $grader in
  facts)
    miss=(); hit=()
    while read -r re; do grep -qiE -- "$re" "$rep" || miss+=("$re"); done < <(jq -r '.facts[]' "$J")
    while read -r re; do [ -n "$re" ] && grep -qiE -- "$re" "$rep" && hit+=("$re"); done < <(jq -r '.forbid // [] | .[]' "$J")
    n=$(jq '.facts | length' "$J")
    s=$(jq -n "($n - ${#miss[@]}) / $n")
    [ ${#miss[@]} -eq 0 ] && [ ${#hit[@]} -eq 0 ] && out true "$s" "all facts"
    out false "$s" "missing: ${miss[*]:-none}; forbidden found: ${hit[*]:-none}"
    ;;
  json)
    got=$(awk '/^```json/{b="";on=1;next} /^```/{if(on){last=b};on=0;next} on{b=b $0 "\n"} END{printf "%s", last}' "$rep")
    norm='walk(if type == "array" then sort else . end)'
    g=$(jq -cS "$norm" <<< "$got" 2> /dev/null) && [ -n "$g" ] || out false 0 "no valid json block"
    e=$(jq -cS ".expect_json | $norm" "$J")
    [ "$g" = "$e" ] && out true 1 "json matches"
    out false 0 "got $g"
    ;;
  check)
    cp "$REPO/.machine-name" "$W/" 2> /dev/null
    (cd "$W" && just check > "$R/grade-check.log" 2>&1) || out false 0 "just check failed (grade-check.log)"
    while read -r re; do
      grep -qE -- "$re" "$patch" || out false 0.5 "check passes, patch lacks: $re"
    done < <(jq -r '.patch_facts // [] | .[]' "$J")
    out true 1 "check passes"
    ;;
  drv)
    got=$(eval_drvs "$W")
    n=0; ok=0; bad=()
    eqv=(); why=()
    while read -r name drv; do
      n=$((n + 1))
      if grep -qx "$name $drv" <<< "$got"; then ok=$((ok + 1)); continue; fi
      mine=$(awk -v n="$name" '$1 == n {print $2}' <<< "$got")
      if [ -n "$mine" ] && [ -e "$drv" ]; then
        # Same build in substance (comments, flake source path): see drv-equiv.py.
        e=$("$EVAL_DIR/drv-equiv.py" "$drv" "$mine" 2> /dev/null)
        if [ "$(jq -r '.equiv // false' <<< "$e" 2> /dev/null)" = true ]; then
          ok=$((ok + 1)); eqv+=("$name ($(jq -r '.notes | join(", ")' <<< "$e"))"); continue
        fi
        why+=("$name: $(jq -r '.why // "?"' <<< "$e" 2> /dev/null)")
      elif [ -z "$mine" ]; then
        why+=("$name: does not evaluate")
      else
        why+=("$name: expected drv not in store")
      fi
      bad+=("$name")
    done < <(jq -r '.expect_drv | to_entries[] | "\(.key) \(.value)"' "$J")
    s=$(jq -n "$ok / $n")
    [ "$ok" -eq "$n" ] && [ ${#eqv[@]} -eq 0 ] && out true 1 "all $n outputs match"
    [ "$ok" -eq "$n" ] && out true 1 "all $n outputs equivalent: $(IFS=';'; echo "${eqv[*]}")"
    out false "$s" "differ or fail to evaluate: ${bad[*]} ($(IFS=';'; echo "${why[*]}"))"
    ;;
  tests)
    mapfile -t files < <(jq -r '.test_files[]' "$J")
    if [ "$(jq -r '.overlay // false' "$J")" = true ]; then
      cp -r "$T/overlay/." "$W/"
    else
      git -C "$W" checkout -q "$(jq -r .commit "$J")" -- "${files[@]}"
    fi
    prof=$TASKS_DIR/profiles/$(jq -r .profile "$J").json
    run_tests "$prof" "$W" "${files[@]}" > "$R/grade-tests.log" 2>&1 && out true 1 "tests pass"
    out false 0 "tests fail (grade-tests.log)"
    ;;
  *) out false 0 "unknown grader $grader" ;;
esac
