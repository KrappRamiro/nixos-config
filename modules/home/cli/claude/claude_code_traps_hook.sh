# Stop hook: after a turn that committed work, remind Claude to add what it
# learned to the repo's "Traps and practices" section (see the repo-traps
# rule). It fires only when the session has a commit it has not reminded
# about yet, so turns that only read or talk stay silent.
#
# stdin: Stop hook JSON. stdout: nothing, or a JSON object whose
# additionalContext makes Claude continue for one more step.

input=$(cat)

# Already continuing because of a Stop hook: never loop.
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = "true" ] && exit 0

# Background work still running: the turn is a pause, not the end of the work.
[ "$(jq '.background_tasks // [] | length' <<<"$input")" -gt 0 ] && exit 0

session=$(jq -r '.session_id // empty' <<<"$input")
transcript=$(jq -r '.transcript_path // empty' <<<"$input")
[[ "$session" =~ ^[A-Za-z0-9_-]+$ ]] || exit 0
[ -r "$transcript" ] || exit 0

# Bash commands in the session that committed or merged work. Each command
# is printed as one JSON string, so a multi-line command counts once.
commits=$(jq -c 'select(.type == "assistant")
  | .message.content[]?
  | select(.type == "tool_use" and .name == "Bash")
  | .input.command' "$transcript" 2>/dev/null |
  grep -cE 'git commit|gh pr merge' || true)

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-traps-hook"
mkdir -p "$state_dir"
seen_file="$state_dir/$session"
seen=$(cat "$seen_file" 2>/dev/null || echo 0)
[[ "$seen" =~ ^[0-9]+$ ]] || seen=0

[ "$commits" -gt "$seen" ] || exit 0
echo "$commits" >"$seen_file"

# Drop the state of sessions older than a week.
find "$state_dir" -type f -mtime +7 -delete 2>/dev/null || true

jq -n '{hookSpecificOutput: {hookEventName: "Stop", additionalContext:
  "Work was committed in this session. Per the repo-traps rule: did anything cost time that the code does not explain (a non-obvious test failure, a tool behaving unexpectedly, something the user had to point out or correct) and would cost time again in other sessions? If so, add or update one bullet in the Traps and practices section of the repo CLAUDE.md, commit it, and mention it in one line. If nothing qualifies, reply with one short line that says so, in the language of the conversation. Never repeat or summarize your previous answer: the user already saw it."}}'
