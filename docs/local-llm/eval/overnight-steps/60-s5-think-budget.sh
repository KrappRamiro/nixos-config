# S5: does capping thinking (4096 tokens, then a short nudge) avoid the
# 15k-token turns without losing passes? Against s2-effort-high.
requires() { [ -f "$NIGHT/steps/30-s2-effort.done" ]; }
run() {
  export LLAMA_ARG_THINK_BUDGET_MESSAGE="Enough thinking. Act on your best plan now."
  local C=$NIGHT/cfg/plain
  ARMS=("budget4k|--reasoning-budget 4096|-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}")
  compare qwen4 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
