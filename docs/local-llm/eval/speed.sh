#!/usr/bin/env bash
# Raw speed of one model with llama-bench: prompt processing (pp) and
# generation (tg), 5 repetitions each, at an empty context and at a context
# already holding DEPTH tokens (agent prompts start around 22k).
# llama-bench reports the mean and standard deviation, so differences
# smaller than about two standard deviations are noise.
#
#   docs/local-llm/eval/speed.sh MODEL [DEPTH] [extra llama-bench args]
#   docs/local-llm/eval/speed.sh qwen4 32768 -ncmoe 28
#   docs/local-llm/eval/speed.sh qwen4 32768 -ctk q8_0,q4_0 -ctv q4_0
#
# MODEL is a llama-swap model or alias. The placement comes from the
# command llama-swap runs for it (device, -ngl, --n-cpu-moe, -ot, load
# mode, flash attention, KV types, batch sizes), so by default this
# measures the deployed configuration; extra arguments are added after and
# win. Speculative decoding is not measured here: use bench.sh. It unloads
# the model llama-swap serves first. Results are appended as JSON lines to
# $EVAL_DATA/speed.jsonl, with the command in each line.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
MODEL=${1:?usage: speed.sh MODEL [DEPTH] [llama-bench args]}; DEPTH=${2:-32768}; shift; [ $# -gt 0 ] && shift
mapfile -t S < <("$EVAL_DIR/llama_args.py" "$MODEL")
BENCH=${LLAMA_BENCH:-${S[0]%-server}-bench}
# Map the server flags that change speed to llama-bench's.
B=()
for ((i = 1; i < ${#S[@]}; i++)); do
  v=${S[i + 1]:-}
  case ${S[i]} in
    --model) B+=(-m "$v") ;;
    --device) B+=(-dev "$v") ;;
    --flash-attn) B+=(-fa "$v") ;;
    --cache-type-k) B+=(-ctk "$v") ;;
    --cache-type-v) B+=(-ctv "$v") ;;
    -ngl | --n-gpu-layers) B+=(-ngl "$v") ;;
    --n-cpu-moe) B+=(-ncmoe "$v") ;;
    -ot | --override-tensor) B+=(-ot "$v") ;;
    --load-mode) B+=(-lm "$v") ;;
    --batch-size) B+=(-b "$v") ;;
    --ubatch-size) B+=(-ub "$v") ;;
    --fit-target) B+=(-fitt "$v") ;;
  esac
done
curl -s -H "Authorization: Bearer $(cat /var/lib/llama-models/api-key)" 127.0.0.1:8091/unload > /dev/null
echo "$BENCH ${B[*]} -p 2048 -n 128 -d 0,$DEPTH -r 5 $*" >&2
"$BENCH" "${B[@]}" -p 2048 -n 128 -d "0,$DEPTH" -r 5 -o jsonl "$@" 2> "$DATA/speed-last.log" |
  jq -c --arg cmd "${B[*]} $*" --arg c "$(repo_commit)" '. + {cmd: $cmd, repo_commit: $c}' |
  tee -a "$DATA/speed.jsonl" |
  jq -r '[.n_prompt, .n_gen, .n_depth, .type_k, .type_v, (.avg_ts * 10 | round / 10), (.stddev_ts * 10 | round / 10)] | @tsv' |
  (printf 'pp\ttg\tdepth\tK\tV\ttok/s\tstddev\n'; cat) | column -t
