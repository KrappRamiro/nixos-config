# Shared helpers for the eval scripts. Source it; do not run it.
# shellcheck shell=bash

EVAL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SELF_REPO=$(git -C "$EVAL_DIR" rev-parse --show-toplevel)
# Tasks for other repositories (for example work code that must not enter
# this public repository) live in a folder outside it: set EVAL_TASKS.
# shellcheck disable=SC2034 # used by the scripts that source this file
TASKS_DIR=${EVAL_TASKS:-$EVAL_DIR/tasks}
# CACHE holds what can be rebuilt (base clones, scratch output). DATA holds
# results to compare months later (results.csv, copies of the runs, monitor
# folders, benchmarks): keep it out of ~/.cache. Private tasks set both.
CACHE=${EVAL_CACHE:-$HOME/.cache/local-llm-eval}
# shellcheck disable=SC2034 # used by the scripts that source this file
DATA=${EVAL_DATA:-$HOME/.local/share/local-llm-eval/results}
mkdir -p "$CACHE" "$DATA"

# repo_commit: short commit of this repository, with -dirty if tracked
# files changed, so a result says which scripts and config produced it.
repo_commit() {
  local c
  c=$(git -C "$SELF_REPO" rev-parse --short HEAD)
  git -C "$SELF_REPO" diff --quiet HEAD -- || c="$c-dirty"
  echo "$c"
}

# task_repo TASK_JSON: the repository a task runs in (default: this one).
task_repo() { jq -r --arg d "$SELF_REPO" '.repo // $d' "$1"; }

# clone_at REPO COMMIT DEST: a clean clone of REPO at COMMIT.
clone_at() {
  rm -rf "$3"
  git clone -q --shared "$1" "$3"
  git -C "$3" -c advice.detachedHead=false checkout -q "$2"
}

# hosts_of: the flake outputs the drv grader compares, "name attr" per line.
hosts_of() {
  printf '%s\n' \
    "desktop nixosConfigurations.desktop.config.system.build.toplevel.drvPath" \
    "thinkpad nixosConfigurations.thinkpad.config.system.build.toplevel.drvPath" \
    "home homeConfigurations.krapp.activationPackage.drvPath"
}

# eval_drvs DIR: prints "name drvPath" for every output that evaluates in
# the git tree at DIR (untracked files are ignored, so git add them first).
eval_drvs() {
  local name attr drv
  while read -r name attr; do
    if drv=$(nix eval --raw "git+file://$1#$attr" 2> /dev/null); then
      echo "$name $drv"
    fi
  done < <(hosts_of)
}

# run_tests PROFILE_JSON DIR FILES...: prepares DIR with the profile's
# "setup" command and runs its "test_cmd" on FILES. The variables in the
# profile's "env" object are exported first. With "env_from", the commands
# run inside that folder's direnv environment (for example its devenv), so
# the toolchain comes from the real checkout. Returns the test exit code.
run_tests() {
  local prof=$1 dir=$2; shift 2
  local from setup cmd script
  from=$(jq -r '.env_from // ""' "$prof"); setup=$(jq -r '.setup // "true"' "$prof"); cmd=$(jq -r .test_cmd "$prof")
  script="cd \"\$1\" && shift && $setup > /dev/null 2>&1 && $cmd \"\$@\""
  (
    while IFS=$'\t' read -r k v; do export "$k=$v"; done < <(jq -r '.env // {} | to_entries[] | "\(.key)\t\(.value)"' "$prof")
    if [ -n "$from" ]; then
      direnv exec "$from" bash -c "$script" _ "$dir" "$@"
    else
      bash -c "$script" _ "$dir" "$@"
    fi
  )
}
