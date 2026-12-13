# s6-minicpm5: is a model that fits in VRAM the fast "Haiku"? Smoke test of
# tool calls, VRAM margin, speed, then the suite (compared with
# s2-effort-high). Sampling and reasoning level from its model card (see
# hosts/desktop/configuration.nix).
requires() { [ -s /var/lib/llama-models/MiniCPM5-15B-A2.5B-Q4_K_M.gguf ]; }
run() {
  local C=$NIGHT/cfg/plain
  local base="-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}"
  if ! dry && [ ! -f "$NIGHT/$STEP-ctx.done" ]; then
    OUT=$DATA/ctx-test/$STEP "$EVAL_DIR/ctx-test.sh" minicpm5 131072 0; echo "exit $?" > "$NIGHT/$STEP-ctx.txt"
    touch "$NIGHT/$STEP-ctx.done"
  fi
  if ! dry && [ ! -f "$NIGHT/$STEP-bench.done" ]; then
    "$EVAL_DIR/bench.sh" minicpm5 "deployed=" && touch "$NIGHT/$STEP-bench.done"
  fi
  # Smoke test: one short task with tool calls, kept as evidence of whether
  # the model (or its configuration) can act as an agent.
  ARMS=("smoke||$base")
  local smoke=$NIGHT/smoke-tasks; mkdir -p "$smoke"; ln -sfn "$PUB_TASKS/host-diff" "$smoke/host-diff"
  compare minicpm5 1 "$smoke"
  ARMS=("base||$base")
  compare minicpm5 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
