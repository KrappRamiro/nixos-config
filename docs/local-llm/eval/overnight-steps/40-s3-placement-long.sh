# S3: does the S0 placement hold over a long agent run (VRAM growth with
# the monitor on the iGPU), and does it lose passes against s2-effort-high?
requires() { [ -f "$NIGHT/s0-placement.env" ] && [ -f "$NIGHT/steps/30-s2-effort.done" ]; }
run() {
  . "$NIGHT/s0-placement.env"
  local long
  long=$(basename "$(command ls -d "$WORK_TASKS"/*/ 2> /dev/null | grep -v profiles | head -1)")
  if [ -n "$long" ] && [ ! -f "$NIGHT/s3-long.done" ]; then
    if dry; then echo "DRY night.sh long task"; else
      EVAL_TASKS=$WORK_TASKS LONG_TASK=$long SKIP_SUITE=1 "$EVAL_DIR/night.sh" qwen4 "$CTX" "$NC" && touch "$NIGHT/s3-long.done"
    fi
  fi
  local C=$NIGHT/cfg/plain
  ARMS=("placement|--ctx-size $CTX --n-cpu-moe $NC|-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}")
  compare qwen4 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
