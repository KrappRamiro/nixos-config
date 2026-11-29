#!/usr/bin/env bash
# Turns a commit of this repository into an eval task, in the style of
# SWE-bench: the agent starts from the commit's parent, gets the commit
# message as the brief, and passes when its patch produces exactly the same
# Nix derivations as the real commit (same drvPath for every host).
#
#   docs/local-llm/eval/mktask.sh COMMIT [ID]
#
# Refuses commits that change flake.lock (the patch would run against
# different inputs) and commits that change no derivation (nothing to
# check). Review the brief it writes: a vague commit message makes an
# unfair task, so edit tasks/ID/brief.md or delete the task.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
REPO=$SELF_REPO
C=$(git -C "$REPO" rev-parse "$1")
ID=${2:-c-$(git -C "$REPO" rev-parse --short "$C")}
P=$(git -C "$REPO" rev-parse "$C^")
if git -C "$REPO" show --format= --name-only "$C" | grep -qx flake.lock; then
  echo "skip $ID: changes flake.lock" >&2; exit 1
fi
W=$CACHE/mktask-$$
clone_at "$REPO" "$P" "$W/parent"
clone_at "$REPO" "$C" "$W/commit"
before=$(eval_drvs "$W/parent")
after=$(eval_drvs "$W/commit")
rm -rf "$W"
if [ -z "$after" ]; then echo "skip $ID: nothing evaluates at the commit" >&2; exit 1; fi
if [ "$before" = "$after" ]; then echo "skip $ID: no derivation changes" >&2; exit 1; fi
D=$TASKS_DIR/$ID
mkdir -p "$D"
{
  echo "Implement the change described below in this repository. It is a NixOS"
  echo "and Home Manager flake; read CLAUDE.md first. Change only what the"
  echo "description asks for. When done, run \`just check\` if the Justfile has"
  echo "that recipe, and fix what it reports. Do not commit."
  echo
  echo "Change description:"
  echo
  git -C "$REPO" log -1 --format='%B' "$C" | sed '/^Co-Authored-By/d'
} > "$D/brief.md"
jq -n --arg id "$ID" --arg base "$P" --arg commit "$C" --arg drvs "$after" '
  {id: $id, kind: "exec", base: $base, commit: $commit, grader: "drv",
   expect_drv: ($drvs | split("\n") | map(select(length > 0) | split(" ") | {key: .[0], value: .[1]}) | from_entries)}' > "$D/task.json"
echo "$D"
