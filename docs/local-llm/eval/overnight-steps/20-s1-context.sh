# S1: what each source of the thinkpad's context costs (global rules, the
# Mentor output style), and what the claude-local fix saves.
requires() { [ -d "$LECTOR_TASKS/lector-next" ]; }
run() {
  local C=$NIGHT/cfg
  mkdir -p "$C"/{plain,trusted,fixed}
  for d in plain trusted fixed; do echo '{"hasCompletedOnboarding": true}' > "$C/$d/.claude.json"; done
  # The fix: claude-local stops reading the global rules written for Claude.
  echo "{\"claudeMdExcludes\": [\"/nix/store/**\", \"$HOME/.claude/rules/**\"]}" > "$C/fixed/settings.json"
  local nostyle='-x --settings -x {"outputStyle":"default"}'
  local trust='-e CLAUDE_LOCAL_TRUST_RUN=1'
  local short="-x --append-system-prompt-file -x $EVAL_DIR/variants/claude-local-rules.md"
  ARMS=(
    "none||-e CLAUDE_LOCAL_CONFIG_DIR=$C/plain $nostyle"
    "rules||-e CLAUDE_LOCAL_CONFIG_DIR=$C/trusted $trust $nostyle"
    "mentor||-e CLAUDE_LOCAL_CONFIG_DIR=$C/plain"
    "both||-e CLAUDE_LOCAL_CONFIG_DIR=$C/trusted $trust"
    "fix||-e CLAUDE_LOCAL_CONFIG_DIR=$C/fixed $trust"
    "fix-short||-e CLAUDE_LOCAL_CONFIG_DIR=$C/fixed $trust $short"
  )
  compare qwen4 5 "$LECTOR_TASKS"
}
