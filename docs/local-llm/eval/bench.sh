#!/usr/bin/env bash
# Speed benchmark of llama-server settings for one model, outside
# llama-swap. Each variant starts the exact command llama-swap runs for
# MODEL (from its generated config, see llama_args.py), with the given
# FLAG VALUE overrides, on port 5899, sends the prompts, and stops it.
#
#   docs/local-llm/eval/bench.sh MODEL "name=[FLAG VALUE ...]" ...
#   docs/local-llm/eval/bench.sh qwen4 "deployed=" "nomtp=--spec-type DROP --spec-draft-n-max DROP"
#   docs/local-llm/eval/bench.sh qwen4 "nc28=--n-cpu-moe 28" "nc31=--n-cpu-moe 31"
#
# It unloads the model llama-swap serves first (both would not fit in
# VRAM). P1 asks for a rewritten file (output repeats the context, like
# agent edits, the best case for speculative decoding); P2 is free
# reasoning with thinking on; P3 is a 20k-token agent-sized prompt. PROMPTS
# runs a subset, for example PROMPTS="P2 P3". Everything runs under
# monitor.py, so each variant also gets peak VRAM, CPU and GPU use.
# Output in $EVAL_DATA/bench/<date>/: bench.jsonl (one line per variant and
# prompt), bench-<name>.log (server log), and the monitor folders.
set -u
. "$(dirname "$0")/lib.sh"
MODEL=${1:?usage: bench.sh MODEL "name=[FLAG VALUE ...]" ...}; shift
OUT=${OUT:-$DATA/bench/$(date +%Y%m%d-%H%M%S)}
mkdir -p "$OUT"
PORT=5899
KEY=$(cat /var/lib/llama-models/api-key)
curl -s -H "Authorization: Bearer $KEY" 127.0.0.1:8091/unload > /dev/null
FILE=$(jq -Rs . < "$SELF_REPO/modules/nix/local-llm.nix")
# P1, P2 and P3 are read through ${!p} below.
# shellcheck disable=SC2034
P1=$(jq -n --argjson f "$FILE" '{messages:[{role:"user",content:("Add a boolean option `verbose` (default false) to this module that adds \"--verbose\" to every model command. Reply with the full modified file only, no explanation.\n\n" + $f)}], max_tokens:700, seed:1, chat_template_kwargs:{enable_thinking:false}}')
# shellcheck disable=SC2034
P2=$(jq -n '{messages:[{role:"user",content:"A Nix flake has three hosts. Two are NixOS and one is Home Manager standalone on Ubuntu. Explain step by step how you would design a Justfile recipe that deploys the right one, and what can go wrong."}], max_tokens:700, seed:1}')
# P3 keeps reading the single-file Claude module from before it was split, so the prompt stays the size past runs measured.
CTX=$(cd "$SELF_REPO" && cat modules/home/gui/sway.nix modules/home/gui/waybar.nix <(git show 18af6e2:modules/home/cli/claude.nix) modules/nix/local-llm.nix modules/home/cli/local-llm.nix | head -c 70000 | jq -Rs .)
# shellcheck disable=SC2034
P3=$(jq -n --argjson f "$CTX" '{messages:[{role:"user",content:("Here are several Nix modules.\n\n" + $f + "\n\nList every option these modules declare with lib.mkOption or mkEnableOption, grouped by file, and say in one sentence what the waybar module does.")}], max_tokens:700, seed:1}')
for spec in "$@"; do
  name=${spec%%=*}; extra=${spec#*=}
  # shellcheck disable=SC2086 # extra is a list of FLAG VALUE words
  mapfile -t cmd < <("$EVAL_DIR/llama_args.py" "$MODEL" --port $PORT -- $extra)
  [ ${#cmd[@]} -gt 0 ] || exit 1
  printf '%s\n' "${cmd[*]}" > "$OUT/bench-$name.cmd"
  systemd-run --user --scope -q --unit="llm-bench-$name-$$" -- "${cmd[@]}" > "$OUT/bench-$name.log" 2>&1 &
  pid=$!
  for _ in $(seq 300); do curl -sf 127.0.0.1:$PORT/health > /dev/null && break; sleep 2; done
  "$EVAL_DIR/monitor.py" -o "$OUT/monitor-$name" -l "bench-$name" --server-log "$OUT/bench-$name.log" 2> /dev/null &
  mon=$!
  for p in ${PROMPTS:-P1 P2 P3}; do
    curl -s 127.0.0.1:$PORT/v1/chat/completions -H 'Content-Type: application/json' -d "${!p}" |
      jq -c --arg n "$name" --arg p "$p" '{config:$n, prompt:$p, gen_tps:.timings.predicted_per_second, gen_n:.timings.predicted_n, pp_tps:.timings.prompt_per_second, pp_n:.timings.prompt_n, draft_n:.timings.draft_n, draft_ok:.timings.draft_n_accepted}' >> "$OUT/bench.jsonl"
  done
  sleep 2; kill "$mon"; wait "$mon"
  kill "$pid"; wait "$pid" 2> /dev/null
done
jq -r '[.config,.prompt,(.gen_tps*10|round/10),(.pp_tps|round),.draft_n,.draft_ok]|@tsv' "$OUT/bench.jsonl" | (printf 'config\tprompt\ttg/s\tpp/s\tdraft\tok\n'; cat) | column -t
"$EVAL_DIR/summary.py" "$OUT"/monitor-*
echo "results: $OUT"
