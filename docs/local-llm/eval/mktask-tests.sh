#!/usr/bin/env bash
# Turns a commit that changes code and its tests into an eval task, the way
# SWE-bench does: the agent starts from the parent with the commit message
# as the brief; grading overlays the commit's test files on the agent's
# patch and runs them. The task is kept only if those tests fail on the
# parent and pass on the commit.
#
#   EVAL_TASKS=~/.local/share/local-llm-eval/work \
#     docs/local-llm/eval/mktask-tests.sh PROFILE COMMIT [ID]
#
# PROFILE is $EVAL_TASKS/profiles/PROFILE.json:
#   {"repo": "/path/to/checkout",      the repository
#    "env_from": "/path/to/checkout",  folder whose direnv/devenv gives the toolchain
#    "setup": "uv sync -q",            run in each clone before tests
#    "test_cmd": "uv run pytest -q",   test files are appended to it
#    "test_regex": "(^|/)tests/",      which changed files are tests
#    "allow": "Bash(uv run pytest:*)"} extra tools for the agent (optional)
#
# Keep tasks for code that must not be public outside this repository: set
# EVAL_TASKS to a local folder.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
PROFILE=$1
PROF=$TASKS_DIR/profiles/$PROFILE.json
REPO=$(jq -r .repo "$PROF")
re=$(jq -r .test_regex "$PROF")
C=$(git -C "$REPO" rev-parse "$2")
ID=${3:-$PROFILE-$(git -C "$REPO" rev-parse --short "$C")}
P=$(git -C "$REPO" rev-parse "$C^")
mapfile -t tests < <(git -C "$REPO" diff --name-only --diff-filter=AM "$P" "$C" | grep -E "$re")
[ ${#tests[@]} -gt 0 ] || { echo "skip $ID: no test files changed" >&2; exit 1; }
W=$CACHE/mktask-$$
trap 'rm -rf "$W"' EXIT
clone_at "$REPO" "$C" "$W/commit"
if ! run_tests "$PROF" "$W/commit" "${tests[@]}" > "$W/after.log" 2>&1; then
  echo "skip $ID: tests fail on the commit itself" >&2; tail -5 "$W/after.log" >&2; exit 1
fi
clone_at "$REPO" "$P" "$W/parent"
git -C "$W/parent" checkout -q "$C" -- "${tests[@]}"
if run_tests "$PROF" "$W/parent" "${tests[@]}" > "$W/before.log" 2>&1; then
  echo "skip $ID: tests already pass on the parent" >&2; exit 1
fi
D=$TASKS_DIR/$ID
mkdir -p "$D"
{
  echo "Implement the change described below in this repository. Read"
  echo "CLAUDE.md first and follow its conventions. Change only what the"
  echo "description asks for; add or update tests if the change needs them."
  echo "Do not commit."
  echo
  echo "Change description:"
  echo
  git -C "$REPO" log -1 --format='%B' "$C" | sed '/^Co-Authored-By/d'
} > "$D/brief.md"
jq -n --arg id "$ID" --arg repo "$REPO" --arg base "$P" --arg commit "$C" --arg prof "$PROFILE" \
  --arg allow "$(jq -r '.allow // ""' "$PROF")" --args '{id: $id, kind: "exec", repo: $repo, base: $base, commit: $commit,
           grader: "tests", profile: $prof, test_files: $ARGS.positional,
           allow: $allow}' "${tests[@]}" > "$D/task.json"
echo "$D"
