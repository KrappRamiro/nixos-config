# S9: does a q8_0/q4_0 KV cache cost quality? It would free VRAM for one or
# two more expert layers on the GPU. Placement from S0; against
# s2-effort-high.
requires() { [ -f "$NIGHT/s0-placement.env" ] && [ -f "$NIGHT/steps/30-s2-effort.done" ]; }
run() {
  . "$NIGHT/s0-placement.env"
  local nc=$NC n
  if [ ! -f "$NIGHT/s9-nc" ]; then
    for n in $((NC - 2)) $((NC - 1)); do
      dry && break
      if OUT=$DATA/ctx-test/s9-nc$n EXTRA="--cache-type-k q8_0 --cache-type-v q4_0" \
        "$EVAL_DIR/ctx-test.sh" qwen4 "$CTX" "$n"; then nc=$n; break; fi
    done
    dry || echo "$nc" > "$NIGHT/s9-nc"
  fi
  nc=$(cat "$NIGHT/s9-nc" 2> /dev/null || echo "$NC")
  local C=$NIGHT/cfg/plain
  ARMS=("kvq|--ctx-size $CTX --n-cpu-moe $nc --cache-type-k q8_0 --cache-type-v q4_0|-e CLAUDE_LOCAL_CONFIG_DIR=$C -x --settings -x {\"outputStyle\":\"default\"}")
  compare qwen4 5 "$PUB_TASKS" "$LECTOR_TASKS"
}
