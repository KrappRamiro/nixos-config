#!/usr/bin/env bash
# Raw speed of one model with llama-bench: prompt processing (pp) and
# generation (tg), 5 repetitions each, at an empty context and at a
# context already holding DEPTH tokens (agent prompts start around 22k).
# llama-bench reports the mean and standard deviation, so differences
# smaller than about two standard deviations are noise.
#
#   docs/local-llm/eval/speed.sh /var/lib/llama-models/MODEL.gguf [DEPTH] [extra llama-bench args]
#   docs/local-llm/eval/speed.sh MODEL.gguf 32768 -ctk q8_0 -ctv q4_0
#
# Unload the model llama-swap serves first (see the README). Speculative
# decoding is not measured here; use bench.sh for that. Results are also
# appended as JSON lines to $EVAL_CACHE/speed.jsonl.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
GGUF=$1; DEPTH=${2:-32768}; shift; [ $# -gt 0 ] && shift
CFG=$(systemctl cat llama-swap | grep -o '/nix/store/[^ ]*\.yaml' | head -1)
SERVER=$(grep -o '/nix/store/[^ ]*/bin/llama-server' "$CFG" | head -1)
BENCH=${LLAMA_BENCH:-${SERVER%-server}-bench}
# Same placement as the server: --fit with its 1024 MiB margin, for a
# context of 96k, and the same flash attention and KV types unless
# overridden by the extra arguments.
"$BENCH" -m "$GGUF" -dev Vulkan0 -fa on -ctk q8_0 -ctv q8_0 -fitt 1024 -fitc 98304 \
  -p 2048 -n 128 -d "0,$DEPTH" -r 5 -o jsonl "$@" 2> "$CACHE/speed-last.log" |
  tee -a "$CACHE/speed.jsonl" |
  jq -r '[.n_prompt, .n_gen, .n_depth, .type_k, .type_v, (.avg_ts * 10 | round / 10), (.stddev_ts * 10 | round / 10)] | @tsv' |
  (printf 'pp\ttg\tdepth\tK\tV\ttok/s\tstddev\n'; cat) | column -t
