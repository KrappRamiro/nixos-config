# ask-local: send one prompt (stdin or argument) to a local model and print
# the answer. No Claude Code, no tools, no repository: text in, text out,
# for small chores such as summarizing, rewording, translating, naming or
# classifying. `url`, `key_file` and `default_model` come from the Nix
# wrapper.

usage() {
  cat <<'EOF'
Usage: ask-local [-m MODEL] [-s SYSTEM] [-n MAX_TOKENS] [-T] [PROMPT]

Reads the prompt from PROMPT or, if absent, from stdin.

  -m MODEL       llama-swap model name (default: the fast model)
  -s SYSTEM      system prompt
  -n MAX_TOKENS  answer length limit (default 2048)
  -T             let the model think first (slower; off by default)

Exit codes: 0 answer printed, 1 request failed or empty answer,
2 bad usage, 3 server unreachable.
EOF
}

model="$default_model"
system=""
max_tokens=2048
thinking=false
while getopts "m:s:n:Th" opt; do
  case "$opt" in
  m) model="$OPTARG" ;;
  s) system="$OPTARG" ;;
  n) max_tokens="$OPTARG" ;;
  T) thinking=true ;;
  h)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
  esac
done
shift $((OPTIND - 1))

if [ $# -gt 0 ]; then
  prompt="$*"
else
  prompt="$(cat)"
fi
if [ -z "${prompt//[[:space:]]/}" ]; then
  echo "ask-local: empty prompt" >&2
  exit 2
fi
if [ ! -r "$key_file" ]; then
  echo "ask-local: cannot read the API key at $key_file" >&2
  exit 3
fi

# Qwen and other reasoning models think by default. With a token limit the
# thinking can use it all and leave `content` empty, so thinking is off
# unless -T asks for it.
body="$(jq -n \
  --arg model "$model" \
  --arg system "$system" \
  --arg prompt "$prompt" \
  --argjson max_tokens "$max_tokens" \
  --argjson thinking "$thinking" \
  '{
    model: $model,
    messages: ((if $system == "" then [] else [{role: "system", content: $system}] end)
      + [{role: "user", content: $prompt}]),
    max_tokens: $max_tokens,
    stream: false,
    chat_template_kwargs: {enable_thinking: $thinking}
  }')"

if ! response="$(printf '%s' "$body" | curl -sS --fail-with-body \
  --connect-timeout 5 --max-time 900 \
  -H "Authorization: Bearer $(cat "$key_file")" \
  -H "Content-Type: application/json" \
  --data-binary @- "$url/v1/chat/completions" 2>&1)"; then
  if printf '%s' "$response" | grep -q "Failed to connect\|Could not resolve\|timed out"; then
    echo "ask-local: server unreachable at $url" >&2
    exit 3
  fi
  echo "ask-local: request failed: $response" >&2
  exit 1
fi

content="$(printf '%s' "$response" | jq -r '.choices[0].message.content // ""')"
if [ -z "${content//[[:space:]]/}" ]; then
  reasoning="$(printf '%s' "$response" | jq -r '.choices[0].message.reasoning_content // ""')"
  if [ -n "${reasoning//[[:space:]]/}" ]; then
    echo "ask-local: the model only returned its reasoning (raise -n or drop -T)" >&2
    printf '%s\n' "$reasoning"
    exit 1
  fi
  echo "ask-local: empty answer" >&2
  exit 1
fi
printf '%s\n' "$content"
