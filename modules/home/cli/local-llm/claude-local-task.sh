# claude-local-task: run one task with the local model in a throwaway git
# clone. The caller (usually a Claude session following the
# delegate-local skill) gets back either a patch to review and apply, or, in
# research mode, a written report. The caller's working tree never changes.
#
# Runs are queued: the server holds one model with one slot, and interleaving
# several agents would also throw away its prompt cache on every turn. Start
# as many runs as you like; each waits for the previous one to finish.
#
# Nix prepends `url` and `key_file` to this script.

usage() {
  cat <<'EOF'
Usage: claude-local-task [options] "brief"
       claude-local-task [options] -f brief.md

Runs the brief with claude-local (the self-hosted model on desktop) inside a
temporary git clone that starts from the current working tree, including
uncommitted and untracked files. Nothing in the current tree changes.

Modes:
  (default)     Execute: the agent edits files. Prints its summary, a
                diffstat and the path of the patch to review.
  -r            Research: the agent investigates and answers with a report.
                Its edits, if any, are discarded. Prints the report.

Options:
  -f FILE       Read the brief from FILE instead of the argument.
  -a TOOLS      Extra allowed tools, comma separated. Defaults:
                execute "Read,Edit,Write,Glob,Grep",
                research "Read,Glob,Grep,WebFetch".
                Example: -a 'Bash(just check:*),Bash(git log:*)'
  -m MODEL      Model name (default: claude-local's default).
  -n NAME       Label for the run folder (default: "task").
  -c FILE       Also copy this gitignored file into the copy (repeatable),
                for example -c .machine-name or -c .env.local.
  -t MINUTES    Time limit once the run starts (default 30).
  -k            Keep the copy after the run (path is printed).
  -x ARG        Extra argument for claude-local (repeatable), for example
                -x --append-system-prompt-file -x /path/rules.md. Used by
                the eval suite to compare variants.
  -e NAME=VALUE Extra environment variable for claude-local (repeatable),
                for example -e CLAUDE_LOCAL_URL=http://127.0.0.1:5899 or
                -e CLAUDE_LOCAL_CONFIG_DIR=/path/to/test-config.
                -e CLAUDE_LOCAL_TRUST_RUN=1 trusts this run's copy in that
                config (loads project settings and imported rules, as an
                interactive session does).
  -h            Show this help.

The agent runs in a bubblewrap sandbox: everything under your home folder
and the repository is read-only except the run's own folder.

Exit codes: 0 done, 2 usage error, 3 server unreachable, 4 agent failed or
timed out (partial output is still printed), 5 sandbox unavailable.
EOF
}

brief=""
brief_file=""
extra_tools=""
model=""
name="task"
minutes=30
keep=0
research=0
copies=()
extra_args=()
extra_env=()
while getopts "f:a:m:n:t:c:x:e:krh" opt; do
  case "$opt" in
    f) brief_file=$OPTARG ;;
    a) extra_tools=$OPTARG ;;
    m) model=$OPTARG ;;
    n) name=$OPTARG ;;
    c) copies+=("$OPTARG") ;;
    t) minutes=$OPTARG ;;
    k) keep=1 ;;
    x) extra_args+=("$OPTARG") ;;
    e)
      [[ "$OPTARG" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || { usage >&2; exit 2; }
      extra_env+=("$OPTARG")
      ;;
    r) research=1 ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

if [ -n "$brief_file" ]; then
  brief=$(cat "$brief_file")
elif [ $# -ge 1 ]; then
  brief=$*
fi
if [ -z "$brief" ]; then
  usage >&2
  exit 2
fi

root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "claude-local-task: not inside a git repository" >&2
  exit 2
}

# The server this run will use: -e CLAUDE_LOCAL_URL=..., else the
# environment, else llama-swap. The health check must test that one.
for kv in "${extra_env[@]}"; do
  case "$kv" in CLAUDE_LOCAL_URL=*) CLAUDE_LOCAL_URL=${kv#*=} ;; esac
done
url=${CLAUDE_LOCAL_URL:-$url}
if [ ! -r "$key_file" ] ||
  ! curl -sf -m 5 -o /dev/null -H "Authorization: Bearer $(cat "$key_file")" "$url/v1/models"; then
  echo "claude-local-task: local LLM server at $url is unreachable (or the key at $key_file is missing)" >&2
  exit 3
fi

base_dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-local-task"
mkdir -p "$base_dir"
out_dir=$(mktemp -d "$base_dir/$(date +%Y%m%d-%H%M%S)-${name//[^A-Za-z0-9_-]/_}-XXXX")
wt="$out_dir/repo"
patch="$out_dir/changes.patch"
report="$out_dir/report.md"
log="$out_dir/agent.json"
printf '%s\n' "$brief" > "$out_dir/brief.md"

cleanup() {
  if [ "$keep" -eq 0 ] && [ -d "$wt" ]; then
    rm -rf "$wt"
  fi
}
trap cleanup EXIT

# Snapshot the tree now, at launch, even if the run has to wait in the queue.
# A shared clone, not a git worktree: inside a worktree Claude Code treats the
# main repository as its working directory, so the agent edited the real
# files. The clone borrows the object store read-only and writes its own.
git clone --quiet --shared --no-checkout "$root" "$wt"
git -C "$wt" checkout --quiet --detach "$(git -C "$root" rev-parse HEAD)"
git -C "$root" diff --binary HEAD | git -C "$wt" apply --allow-empty --whitespace=nowarn
git -C "$root" ls-files --others --exclude-standard -z |
  (cd "$root" && xargs -0 -r cp --parents -t "$wt")
for f in "${copies[@]}"; do
  (cd "$root" && cp --parents -- "$f" "$wt")
done
# The starting point as a tree object (no commit, no identity), so the patch
# holds only the agent's changes. Staging also makes new files visible to Nix
# flakes inside the copy.
git -C "$wt" add -A
base=$(git -C "$wt" write-tree)

# The local model's context window is small (96k) and long files fill it:
# in our evals most failures on large repositories were runs that read
# whole 10k-token files, some twice, and ran out of context.
budget="Your context window is small; keep it for the work. Find things with grep -n, rg or find before reading. Read files by range (Read with offset and limit) instead of whole files or cat dumps; for a long doc, read its headings first, then only the sections you need. Never read the same content twice: take notes in your reply instead."

if [ "$research" -eq 1 ]; then
  tools="Read,Glob,Grep,WebFetch"
  prompt="You are a research agent working in a copy of a git repository. Investigate the question below on your own: decide what to read, search and check. Work only inside the current directory, with relative paths. Do not modify files. Stay within the scope given. $budget

When you are done, your final reply is the report. Structure it as:
## Answer
## Evidence
(file:line references, command output or URLs that back each point)
## Open questions
## Confidence
(high, medium or low, and why)

$brief"
else
  tools="Read,Edit,Write,Glob,Grep"
  prompt="You are working in a copy of a git repository. Work only inside the current directory, with relative paths; everything outside it is read-only. Do exactly this task, nothing more. Do not commit. When done, reply with a short summary of what you changed and the result of any check you ran. $budget

$brief"
fi
if [ -n "$extra_tools" ]; then
  tools="$tools,$extra_tools"
fi

# Sandbox: the agent's permissions only limit which tools it may use, not
# where, and it can know the real repository's path. So run it under
# bubblewrap with the home folder and the repository read-only, except for
# this run's folder and its own Claude config.
config_dir=${CLAUDE_LOCAL_CONFIG_DIR:-$HOME/.claude-local}
for kv in "${extra_env[@]}"; do
  case "$kv" in CLAUDE_LOCAL_CONFIG_DIR=*) config_dir=${kv#*=} ;; esac
done
mkdir -p "$HOME/.claude-local" "$config_dir"
sandbox=(
  bwrap --dev-bind / /
  --ro-bind "$HOME" "$HOME"
  --ro-bind "$root" "$root"
  --bind "$out_dir" "$out_dir"
  --bind "$HOME/.claude-local" "$HOME/.claude-local"
  --bind "$config_dir" "$config_dir"
)
if [ -d "$HOME/.cache/nix" ]; then
  sandbox+=(--bind "$HOME/.cache/nix" "$HOME/.cache/nix")
fi
sandbox+=(--chdir "$wt" --)
if ! bwrap --dev-bind / / -- true 2>/dev/null; then
  echo "claude-local-task: bubblewrap cannot create a sandbox here (user namespaces blocked?); refusing to run unsandboxed" >&2
  exit 5
fi

# Wait for earlier runs (from any session on this machine).
lock="${XDG_RUNTIME_DIR:-/tmp}/claude-local-task.lock"
exec 9> "$lock"
if ! flock -n 9; then
  echo "claude-local-task: waiting for an earlier run to finish..." >&2
  flock 9
fi

# Test hook for the eval suite: -e CLAUDE_LOCAL_TRUST_RUN=1 marks this run's
# copy as trusted, with external CLAUDE.md imports approved, in the config
# folder's .claude.json. Claude Code trusts only the exact folder, and
# without trust -p skips the project's .claude/settings.json (output style)
# and every imported file (global rules), so a run would not get the
# context an interactive session gets. Meant for a test config folder.
for kv in "${extra_env[@]}"; do
  if [ "$kv" = CLAUDE_LOCAL_TRUST_RUN=1 ]; then
    cj="$config_dir/.claude.json"
    [ -s "$cj" ] || echo '{"hasCompletedOnboarding": true}' > "$cj"
    jq --arg p "$wt" '.projects[$p] += {hasTrustDialogAccepted: true,
      hasClaudeMdExternalIncludesApproved: true,
      hasClaudeMdExternalIncludesWarningShown: true}' "$cj" > "$cj.tmp" && mv "$cj.tmp" "$cj"
  fi
done

status=0
(
  cd "$wt"
  if [ -n "$model" ]; then
    export CLAUDE_LOCAL_MODEL="$model"
  fi
  # Keep Python bytecode caches out of the patch in repos without .gitignore.
  export PYTHONDONTWRITEBYTECODE=1
  for kv in "${extra_env[@]}"; do export "${kv?}"; done
  # Every event as it happens (turns, tool calls, results), each line
  # stamped with the time it arrived, in stream.jsonl. The last event is
  # the same result object --output-format json prints, kept as agent.json.
  timeout --kill-after=30 "$((minutes * 60))" "${sandbox[@]}" \
    claude-local -p "$prompt" --allowedTools "$tools" \
    --output-format stream-json --verbose "${extra_args[@]}" |
    while IFS= read -r line; do
      printf '{"ts":%s,"event":%s}\n' "$(date +%s.%3N)" "$line"
    done
  exit "${PIPESTATUS[0]}"
) > "$out_dir/stream.jsonl" 2> "$out_dir/agent.stderr" || status=$?
flock -u 9
# The final result event, or nothing if the run was killed before it.
jq -c 'select(.event.type == "result") | .event' "$out_dir/stream.jsonl" 2> /dev/null | tail -n 1 > "$log" || true

stats=$(jq -r '"turns: \(.num_turns // "?")  seconds: \((.duration_ms // 0) / 1000 | floor)  error: \(.is_error | tostring)"' "$log" 2>/dev/null || echo "(no JSON result)")
jq -r '.result // empty' "$log" > "$report" 2>/dev/null || true

if [ "$research" -eq 1 ]; then
  echo "== Report ($stats)"
  if [ -s "$report" ]; then cat "$report"; else tail -n 20 "$out_dir/agent.stderr"; fi
  echo
  echo "report: $report"
else
  git -C "$wt" add -A
  git -C "$wt" diff --cached --binary "$base" > "$patch"
  echo "== Agent summary ($stats)"
  if [ -s "$report" ]; then cat "$report"; else tail -n 20 "$out_dir/agent.stderr"; fi
  echo
  echo "== Changes"
  if [ -s "$patch" ]; then
    git -C "$wt" diff --cached --stat "$base"
  else
    echo "(no changes)"
  fi
  echo
  echo "patch:  $patch"
  echo "apply:  git -C $root apply $patch"
fi
echo "brief:  $out_dir/brief.md"
echo "log:    $log"
if [ "$keep" -eq 1 ]; then
  echo "copy kept: $wt"
fi

if [ "$status" -ne 0 ]; then
  echo "claude-local-task: agent exited with status $status (124 means time limit)" >&2
  exit 4
fi
