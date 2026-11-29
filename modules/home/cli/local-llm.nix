{
  lib,
  config,
  pkgs,
  ...
}:
# `claude-local`: Claude Code against the self-hosted models on desktop
# (modules/nix/local-llm.nix). It uses its own config dir, ~/.claude-local,
# so the normal `claude` login, settings, plugins and MCP servers stay
# untouched, and the local model does not have to read their long prompts.
let
  cfg = config.localLlm;

  claudeLocal = pkgs.writeShellApplication {
    name = "claude-local";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      key_file=${lib.escapeShellArg cfg.apiKeyFile}
      if [ ! -r "$key_file" ]; then
        echo "claude-local: cannot read the API key at $key_file" >&2
        echo "Copy /var/lib/llama-models/api-key from desktop there." >&2
        exit 1
      fi
      model="''${CLAUDE_LOCAL_MODEL:-${cfg.model}}"

      export CLAUDE_CONFIG_DIR="$HOME/.claude-local"
      mkdir -p "$CLAUDE_CONFIG_DIR"
      # Skip the first-run login and theme screens.
      if [ ! -e "$CLAUDE_CONFIG_DIR/.claude.json" ]; then
        echo '{"hasCompletedOnboarding": true}' > "$CLAUDE_CONFIG_DIR/.claude.json"
      fi

      export ANTHROPIC_BASE_URL=${lib.escapeShellArg cfg.url}
      ANTHROPIC_AUTH_TOKEN="$(cat "$key_file")"
      export ANTHROPIC_AUTH_TOKEN
      unset ANTHROPIC_API_KEY
      # Every model tier maps to the same local model: a different name
      # would make llama-swap unload it and load another one.
      export ANTHROPIC_MODEL="$model"
      export ANTHROPIC_DEFAULT_OPUS_MODEL="$model"
      export ANTHROPIC_DEFAULT_SONNET_MODEL="$model"
      export ANTHROPIC_DEFAULT_HAIKU_MODEL="$model"
      export CLAUDE_CODE_SUBAGENT_MODEL="$model"
      # The attribution header changes on every request and invalidates the
      # server's prompt cache, which makes each turn much slower (Unsloth).
      export CLAUDE_CODE_ATTRIBUTION_HEADER=0
      export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
      # Load every tool up front. With tool search, tool results carry
      # `tool_reference` blocks that the Qwen chat template rejects (HTTP 500
      # "Unexpected item type in content").
      export ENABLE_TOOL_SEARCH=false
      # Local generation is slower than the API: allow long responses.
      export API_TIMEOUT_MS=1800000
      exec claude "$@"
    '';
  };

  # Runs one task with the local model in a throwaway git clone and
  # prints a patch (execute mode) or a report (research mode, -r). Runs
  # queue up one after another. The delegate-local skill tells Claude
  # sessions how to use it.
  claudeLocalTask = pkgs.writeShellApplication {
    name = "claude-local-task";
    runtimeInputs = [
      claudeLocal
      pkgs.coreutils
      pkgs.curl
      pkgs.findutils
      pkgs.git
      pkgs.jq
      pkgs.util-linux # flock, for the run queue
      pkgs.bubblewrap # sandbox for the agent
    ];
    text = ''
      url=${lib.escapeShellArg cfg.url}
      key_file=${lib.escapeShellArg cfg.apiKeyFile}
    ''
    + builtins.readFile ./local-llm/claude-local-task.sh;
  };
in
{
  options.localLlm = {
    enable = lib.mkEnableOption "claude-local, Claude Code against the self-hosted LLMs";

    url = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:8091";
      description = "Base URL of the llama-swap API on desktop.";
    };

    apiKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.configHome}/local-llm/api-key";
      defaultText = lib.literalExpression ''"''${config.xdg.configHome}/local-llm/api-key"'';
      description = ''
        File that holds the API key (one line). On desktop it is
        /var/lib/llama-models/api-key; on other machines, a copy of it.
      '';
    };

    model = lib.mkOption {
      type = lib.types.str;
      default = "qwen3.6-27b";
      description = ''
        Default model (best quality, slow). CLAUDE_LOCAL_MODEL or
        `claude-local-task -m` override it, for example with `qwen-fast`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      claudeLocal
      claudeLocalTask
    ];

    # Every Claude session on this host considers handing mechanical edits to
    # the local model: the rule (always loaded, short) points to the skill
    # (loaded on demand, with the details). claude-local sessions do not see
    # either, because they use their own config dir.
    programs.claude-code = {
      skills.delegate-local = ./local-llm/delegate-local-skill.md;
      rules.delegate-local = ./local-llm/delegate-local-rule.md;
    };
  };
}
