# S2: does thinking less shorten a task without losing passes? low through
# Claude Code (--effort, sent as output_config) and low set on the server
# (--reasoning-effort, in case llama-server ignores the request's effort).
# Clean context. s2-effort-high is the base for S3, S5, S8 and S9.
requires() { [ -d "$LECTOR_TASKS/lector-next" ]; }
run() {
  local C=$NIGHT/cfg/plain
  mkdir -p "$C"; [ -s "$C/.claude.json" ] || echo '{"hasCompletedOnboarding": true}' > "$C/.claude.json"
  local base="-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}"
  ARMS=(
    "high||$base"
    "low-claude||$base -x --effort -x low"
    "low-server|--reasoning-effort low|$base"
  )
  compare qwen4 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
