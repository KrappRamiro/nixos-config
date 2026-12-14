#!/usr/bin/env bash
# mktask.sh ID...: turns eval tasks (docs/local-llm/eval/tasks/ID) into Harbor
# tasks under $HARBOR_TASKS (default ~/.local/share/local-llm-eval/harbor/tasks).
# Only exec tasks with the drv grader for now.
#
# The container gets a fresh git repository with one commit (the task's base
# tree), so the reference commit is not in its history. It mounts the host's
# /nix read-only and uses the host's nix daemon, so flake evaluation shares
# the host store, and finds the model through a Unix socket in $HARBOR/sock
# (bridge.sh), because rootless Docker cannot reach the host's 127.0.0.1.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eval_dir=$(dirname "$here")
repo=$(git -C "$here" rev-parse --show-toplevel)
harbor=${HARBOR:-$HOME/.local/share/local-llm-eval/harbor}
out_root=${HARBOR_TASKS:-$harbor/tasks}
env_path=$(readlink -f "$harbor/env") || {
  echo "build the env first: nix build --impure -f $here/env.nix -o $harbor/env" >&2
  exit 1
}

for id in "$@"; do
  src=$eval_dir/tasks/$id
  j=$src/task.json
  kind=$(jq -r .kind "$j")
  grader=$(jq -r .grader "$j")
  if [ "$kind" != exec ] || [ "$grader" != drv ]; then
    echo "$id: only exec/drv tasks are supported (got $kind/$grader)" >&2
    continue
  fi
  base=$(jq -r .base "$j")
  commit=$(jq -r .commit "$j")
  out=$out_root/$id
  rm -rf "$out"
  mkdir -p "$out/environment/app" "$out/solution" "$out/tests"

  # Workspace: the base tree as a new repository with a single commit.
  git -C "$repo" archive "$base" | tar -x -C "$out/environment/app"
  (
    cd "$out/environment/app"
    git init -q -b main
    git add -A
    GIT_AUTHOR_DATE="2000-01-01T00:00:00Z" GIT_COMMITTER_DATE="2000-01-01T00:00:00Z" \
      git -c user.name=eval -c user.email=eval@localhost commit -q -m base
    echo desktop > .machine-name
  )

  sed "s|@ENV@|$env_path|g" "$here/template/Dockerfile" > "$out/environment/Dockerfile"
  cp "$here/template/entrypoint.sh" "$out/environment/"
  sed "s|@SOCK@|$harbor/sock|g" "$here/template/docker-compose.yaml" > "$out/environment/docker-compose.yaml"

  git -C "$repo" diff "$base" "$commit" > "$out/solution/ref.patch"
  cp "$here/template/solve.sh" "$out/solution/"

  cp "$here/template/test-drv.sh" "$out/tests/test.sh"
  cp "$eval_dir/drv-equiv.py" "$out/tests/"
  jq -r '.expect_drv | to_entries[] | "\(.key) \(.value)"' "$j" > "$out/tests/expect.txt"

  cp "$src/brief.md" "$out/instruction.md"
  sed "s|@ID@|$id|g; s|@GRADER@|$grader|g" "$here/template/task.toml" > "$out/task.toml"
  chmod +x "$out/environment/entrypoint.sh" "$out/solution/solve.sh" "$out/tests/test.sh"
  echo "$out"
done
