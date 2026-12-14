#!/usr/bin/env bash
# bridge.sh [TARGET] [PROXY_OUT]: serves the model to Harbor containers.
# Rootless Docker cannot reach the host's 127.0.0.1, so containers connect to
# a Unix socket in $HARBOR/sock (mounted at /run/llm, see entrypoint.sh).
# Path: container 127.0.0.1:5890 -> socket -> log-proxy.py 127.0.0.1:5891
# -> TARGET (default llama-swap). log-proxy keeps every request and streamed
# chunk in PROXY_OUT. Runs in the foreground; stop it with Ctrl-C or kill.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
harbor=${HARBOR:-$HOME/.local/share/local-llm-eval/harbor}
target=${1:-http://127.0.0.1:8091}
out=${2:-$harbor/proxy/$(date +%Y%m%d-%H%M%S)}
port=${BRIDGE_PORT:-5891}
mkdir -p "$harbor/sock" "$out"
sock=$harbor/sock/llm.sock

python3 -I "$here/../log-proxy.py" "$port" "$target" "$out" &
proxy=$!
nix run nixpkgs#socat -- "UNIX-LISTEN:$sock,fork,unlink-early,mode=600" "TCP:127.0.0.1:$port" &
socat=$!
trap 'kill $proxy $socat 2> /dev/null; rm -f "$sock"' EXIT INT TERM
echo "bridge: $sock -> 127.0.0.1:$port -> $target (log $out)"
wait
