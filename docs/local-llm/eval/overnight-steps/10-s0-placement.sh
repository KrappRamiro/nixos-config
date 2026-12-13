# S0: which 200k placement keeps the 1.5 GB VRAM margin, and which batch
# size and MTP draft length are fastest. Nothing is deployed.
requires() { true; }
run() {
  local nc ctx best=""
  if [ ! -f "$NIGHT/s0-placement.env" ]; then
    for ctx_nc in 204800:32 204800:33 204800:34 204800:35 131072:29 131072:30; do
      ctx=${ctx_nc%:*}; nc=${ctx_nc#*:}
      dry && { echo "DRY ctx-test qwen4 $ctx $nc"; continue; }
      OUT=$DATA/ctx-test/s0-$ctx-nc$nc "$EVAL_DIR/ctx-test.sh" qwen4 "$ctx" "$nc"
      echo "ctx $ctx nc $nc exit $?" >> "$NIGHT/s0-ctx.txt"
    done
    # Fewest expert layers in RAM that pass, preferring 200k.
    best=$(awk '$6 == 0 { print $2, $4 }' "$NIGHT/s0-ctx.txt" 2> /dev/null | sort -k1,1nr -k2,2n | head -1)
    [ -n "$best" ] || best="131072 31"
    dry || printf 'CTX=%s\nNC=%s\n' $best > "$NIGHT/s0-placement.env"
  fi
  dry && return 0
  . "$NIGHT/s0-placement.env"
  local -a v=()
  for p in "deployed=" "s0=--ctx-size $CTX --n-cpu-moe $NC"; do
    local n=${p%%=*} f=${p#*=}
    for ub in 1024 2048 4096; do v+=("$n-ub$ub=$f --ubatch-size $ub --batch-size $ub"); done
    for d in 1 3; do v+=("$n-mtp$d=$f --spec-draft-n-max $d"); done
  done
  # 5 repetitions, the variant order reversed every other one.
  for r in 1 2 3 4 5; do
    [ -f "$NIGHT/s0-bench-$r.done" ] && continue
    pause_point || true
    if [ $((r % 2)) -eq 0 ]; then
      local -a rv=(); for ((i = ${#v[@]} - 1; i >= 0; i--)); do rv+=("${v[$i]}"); done
      "$EVAL_DIR/bench.sh" qwen4 "${rv[@]}"
    else
      "$EVAL_DIR/bench.sh" qwen4 "${v[@]}"
    fi && touch "$NIGHT/s0-bench-$r.done"
  done
}
