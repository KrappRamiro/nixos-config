#!/usr/bin/env bash
# VRAM check of one placement before deploying it: starts the command
# llama-swap runs for MODEL with --ctx-size CTX and --n-cpu-moe NCMOE, on
# port 5899, under monitor.py (1 s samples), sends one prompt of about
# PROMPT_TOKENS tokens (default 25000), and checks the peak against the
# margin rule: at least 1.5 GB (MARGIN_MIB, default 1536) of VRAM free.
#
#   docs/local-llm/eval/ctx-test.sh MODEL CTX NCMOE [PROMPT_TOKENS]
#   docs/local-llm/eval/ctx-test.sh qwen4 204800 32
#
# Exit 0 when the margin holds, 3 when it does not, 1 on errors. With
# KEEP=1 the server keeps running on port 5899 when the margin holds (for
# an agent run against it, see night.sh); its PID is in $OUT/server.pid.
# Output in $EVAL_DATA/ctx-test/<date>-<model>-<ctx>-nc<n>/: server.log,
# server.cmd, response.json, monitor/ and verdict.txt.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
MODEL=${1:?usage: ctx-test.sh MODEL CTX NCMOE [PROMPT_TOKENS]}
CTX=${2:?CTX}; NC=${3:?NCMOE}; NTOK=${4:-25000}
MARGIN=${MARGIN_MIB:-1536}
PORT=5899
OUT=${OUT:-$DATA/ctx-test/$(date +%Y%m%d-%H%M%S)-$MODEL-$CTX-nc$NC}
mkdir -p "$OUT"
KEY=$(cat /var/lib/llama-models/api-key)
curl -s -H "Authorization: Bearer $KEY" 127.0.0.1:8091/unload > /dev/null
sleep 3

# EXTRA: more FLAG VALUE overrides, for example EXTRA="--cache-type-k q8_0".
# shellcheck disable=SC2086 # EXTRA is split on purpose
mapfile -t cmd < <("$EVAL_DIR/llama_args.py" "$MODEL" --port $PORT -- --ctx-size "$CTX" --n-cpu-moe "$NC" --alias "$MODEL" ${EXTRA:-})
[ ${#cmd[@]} -gt 0 ] || exit 1
printf '%s\n' "${cmd[*]}" > "$OUT/server.cmd"
# Own systemd scope, so monitor.py reads this server's own pressure (PSI).
systemd-run --user --scope -q --unit="llm-ctx-test-$$" -- "${cmd[@]}" > "$OUT/server.log" 2>&1 &
SPID=$!
echo "$SPID" > "$OUT/server.pid"
"$EVAL_DIR/monitor.py" -o "$OUT/monitor" -l "ctx-$CTX-nc$NC" --server-log "$OUT/server.log" 2> /dev/null &
MON=$!
cleanup() {
  kill "$MON" 2> /dev/null; wait "$MON" 2> /dev/null
  if [ "${KEEP:-0}" != 1 ] || [ "${verdict:-FAIL}" != PASS ]; then kill "$SPID" 2> /dev/null; wait "$SPID" 2> /dev/null; fi
}
trap cleanup EXIT

for _ in $(seq 300); do
  curl -sf 127.0.0.1:$PORT/health > /dev/null && break
  kill -0 "$SPID" 2> /dev/null || { echo "ctx-test: llama-server exited, see $OUT/server.log" >&2; exit 1; }
  sleep 2
done

# The prompt: this repository's text, cut to about NTOK tokens with the
# server's own tokenizer.
# Files, not arguments: one argument is limited to 128 KiB.
P=$OUT/prompt.txt
(cd "$SELF_REPO" && git ls-files '*.nix' '*.md' '*.sh' | xargs cat 2> /dev/null | head -c $((NTOK * 4))) > "$P"
n=$(jq -n --rawfile t "$P" '{content:$t}' | curl -s 127.0.0.1:$PORT/tokenize -d @- | jq '.tokens | length')
python3 -I -c 'import sys; p, k = sys.argv[1], float(sys.argv[2]); t = open(p).read(); open(p, "w").write(t[:int(len(t) * k)])' "$P" "$(jq -n "$NTOK / $n")"
jq -n --rawfile t "$P" '{messages:[{role:"user",content:("Here is a configuration repository.\n\n" + $t + "\n\nName the three largest Nix modules in it and say in one sentence what each does.")}], max_tokens:400, seed:1}' |
  curl -s 127.0.0.1:$PORT/v1/chat/completions -H 'Content-Type: application/json' -d @- > "$OUT/response.json"
sleep 3
kill "$MON"; wait "$MON" 2> /dev/null

S=$OUT/monitor/samples.csv
read -r peak minfree < <(python3 -I -c '
import csv, sys
r = list(csv.DictReader(open(sys.argv[1])))
print(max(int(x["vram_mib"]) for x in r), min(int(x["vram_free_mib"]) for x in r))' "$S")
verdict=FAIL
[ "$minfree" -ge "$MARGIN" ] && verdict=PASS
{
  echo "model $MODEL ctx $CTX n-cpu-moe $NC prompt $(jq '.timings.prompt_n' "$OUT/response.json") tokens"
  echo "peak VRAM $peak MiB, min free $minfree MiB (margin $MARGIN): $verdict"
  jq -r '"prompt \(.timings.prompt_per_second | round) tok/s, generation \(.timings.predicted_per_second * 10 | round / 10) tok/s"' "$OUT/response.json"
  echo "RAM available min $(python3 -I -c 'import csv,sys; print(min(int(x["mem_avail_mib"]) for x in csv.DictReader(open(sys.argv[1]))))' "$S") MiB"
} | tee "$OUT/verdict.txt"
echo "results: $OUT"
[ "$verdict" = PASS ] || exit 3
