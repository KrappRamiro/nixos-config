#!/usr/bin/env bash
# Speed benchmark of llama-server settings for one model, outside llama-swap.
# Unload the served model first, or both will not fit in VRAM:
#
#   curl -H "Authorization: Bearer $(cat /var/lib/llama-models/api-key)" \
#     127.0.0.1:8091/unload
#   docs/local-llm/eval/bench.sh /var/lib/llama-models/<model>.gguf \
#     hosts/desktop/qwen3.8-chat-template.jinja \
#     "base=--ctx-size 98304" "ngram=--ctx-size 98304 --spec-type ngram-mod"
#
# Pass "" as the template to use the one inside the GGUF. Each
# "<name>=<extra args>" starts a server with the base args below plus the
# extra ones, sends two prompts, and stops it. P1 asks for a rewritten file
# (output repeats the context, like agent edits); P2 is free reasoning with
# thinking on; P3 is a 20k-token agent-sized prompt (see below). PROMPTS
# runs a subset, for example PROMPTS="P2 P3". One JSON line per (config,
# prompt) goes to $OUT/bench.jsonl, and the server log to
# $OUT/bench-<name>.log. LLAMA_SERVER and DEVICE (default Vulkan0) select
# another build, for example a ROCm one with DEVICE=ROCm0. Keep the base
# args in sync with modules/nix/local-llm.nix and the model's sampling
# settings.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(git -C "$HERE" rev-parse --show-toplevel)
OUT=${OUT:-$HOME/.cache/local-llm-eval/bench-$(date +%Y%m%d-%H%M)}
mkdir -p "$OUT"
# The llama-server that llama-swap runs, taken from its generated config.
CFG=$(systemctl cat llama-swap | grep -o '/nix/store/[^ ]*\.yaml' | head -1)
B=${LLAMA_SERVER:-$(grep -o '/nix/store/[^ ]*/bin/llama-server' "$CFG" | head -1)}
GGUF=$1; TPL=$2; shift 2
PORT=5899
BASE="--host 127.0.0.1 --port $PORT --model $GGUF --device ${DEVICE:-Vulkan0} --flash-attn on --cache-type-k q8_0 --cache-type-v q8_0 --parallel 1 --jinja --no-webui --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0"
[ -n "$TPL" ] && BASE="$BASE --chat-template-file $TPL"
FILE=$(jq -Rs . < "$REPO/modules/nix/local-llm.nix")
# P1 and P2 are read through ${!p} below.
# shellcheck disable=SC2034
P1=$(jq -n --argjson f "$FILE" '{messages:[{role:"user",content:("Add a boolean option `verbose` (default false) to this module that adds \"--verbose\" to every model command. Reply with the full modified file only, no explanation.\n\n" + $f)}], max_tokens:700, seed:1, chat_template_kwargs:{enable_thinking:false}}')
# shellcheck disable=SC2034
P2=$(jq -n '{messages:[{role:"user",content:"A Nix flake has three hosts. Two are NixOS and one is Home Manager standalone on Ubuntu. Explain step by step how you would design a Justfile recipe that deploys the right one, and what can go wrong."}], max_tokens:700, seed:1}')
# P3 is an agent-sized prompt (about 20k tokens of this repository's
# modules), so it measures prompt speed and generation at a realistic depth.
CTX=$(cd "$REPO" && cat modules/home/gui/sway.nix modules/home/gui/waybar.nix modules/home/cli/claude.nix modules/nix/local-llm.nix modules/home/cli/local-llm.nix | head -c 70000 | jq -Rs .)
# shellcheck disable=SC2034
P3=$(jq -n --argjson f "$CTX" '{messages:[{role:"user",content:("Here are several Nix modules.\n\n" + $f + "\n\nList every option these modules declare with lib.mkOption or mkEnableOption, grouped by file, and say in one sentence what the waybar module does.")}], max_tokens:700, seed:1}')
for spec in "$@"; do
  name=${spec%%=*}; extra=${spec#*=}
  # shellcheck disable=SC2086
  $B $BASE $extra > "$OUT/bench-$name.log" 2>&1 &
  pid=$!
  for _ in $(seq 300); do curl -sf 127.0.0.1:$PORT/health > /dev/null && break; sleep 2; done
  for p in ${PROMPTS:-P1 P2 P3}; do
    curl -s 127.0.0.1:$PORT/v1/chat/completions -H 'Content-Type: application/json' -d "${!p}" |
      jq -c --arg n "$name" --arg p "$p" '{config:$n, prompt:$p, gen_tps:.timings.predicted_per_second, gen_n:.timings.predicted_n, pp_tps:.timings.prompt_per_second, pp_n:.timings.prompt_n, draft_n:.timings.draft_n, draft_ok:.timings.draft_n_accepted}' >> "$OUT/bench.jsonl"
  done
  kill $pid; wait $pid 2>/dev/null
done
jq -r '[.config,.prompt,(.gen_tps*10|round/10),(.pp_tps|round),.draft_n,.draft_ok]|@tsv' "$OUT/bench.jsonl" | column -t
