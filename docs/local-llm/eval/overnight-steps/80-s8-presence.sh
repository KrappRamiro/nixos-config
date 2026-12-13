# S8: does a presence penalty (the card allows 0 to 2) reduce the
# indecision loops ("Actually" x56)? Against s2-effort-high.
requires() { [ -f "$NIGHT/steps/30-s2-effort.done" ]; }
run() {
  local C=$NIGHT/cfg/plain
  ARMS=("presence1|--presence-penalty 1.0|-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}")
  compare qwen4 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
