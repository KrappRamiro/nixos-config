#!/usr/bin/env bash
# run.sh JOB_NAME [harbor run options...]: runs Harbor's Claude Code agent
# with the same setup as claude-local (the "base" arm), against the model
# behind bridge.sh (start that first). Every setting comes from the deployed
# claude-local wrapper, so the arm follows daily use; extra options (-p TASK,
# -k REPS, --ak ...) go after the job name and win over these.
#   docs/local-llm/eval/harbor/run.sh spike-base -p ~/.local/share/local-llm-eval/harbor/tasks/c-29aaf4a
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
harbor=${HARBOR:-$HOME/.local/share/local-llm-eval/harbor}
job=$1; shift

wrapper=$(readlink -f "$(command -v claude-local)")
settings=$(grep -o -- '--settings [^ ]*' "$wrapper" | cut -d' ' -f2)
tools=$(grep -o -- "--tools [^ ]*" "$wrapper" | cut -d' ' -f2 | tr -d "'")
model=${MODEL:-$(grep -o 'CLAUDE_LOCAL_MODEL:-[^}]*' "$wrapper" | cut -d- -f2-)}
# window and read limit for this model, from the wrapper's case table
line=$(grep -E "^ *'?$model'?\)" "$wrapper" || true)
window=$(sed -n 's/.*window=\([0-9]*\).*/\1/p' <<< "$line")
read_max=$(sed -n 's/.*read=\([0-9]*\).*/\1/p' <<< "$line")
mode=$(jq -r '.permissions.defaultMode' "$settings")

# The key reaches the agent through the environment, not the job config.
ANTHROPIC_AUTH_TOKEN=$(cat /var/lib/llama-models/api-key)
export ANTHROPIC_AUTH_TOKEN
export ANTHROPIC_BASE_URL=http://127.0.0.1:5890
unset ANTHROPIC_API_KEY

cd "$harbor"
PYTHONPATH=$here exec uvx --from harbor==0.28.0 harbor run \
  -a local_claude:LocalClaudeCode -m "anthropic/$model" \
  -o "$harbor/jobs" --job-name "$job" -n 1 \
  --ak "config=$settings" --ak "tools=$tools" --ak "permission_mode=$mode" \
  --ae CLAUDE_CODE_ATTRIBUTION_HEADER=0 --ae ENABLE_TOOL_SEARCH=false \
  --ae API_TIMEOUT_MS=1800000 \
  ${window:+--ae CLAUDE_CODE_AUTO_COMPACT_WINDOW=$window} \
  ${read_max:+--ae CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS=$read_max} \
  "$@"
