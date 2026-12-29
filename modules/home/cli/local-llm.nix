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

  # Passed with --settings, so it sits on top of ~/.claude-local/settings.json
  # (still writable for your own allow rules).
  # - Auto mode's safety check runs on Anthropic's servers and never reaches
  #   llama-swap, so in auto mode every action asks. Turn auto mode off and
  #   start in acceptEdits: edits and file commands in the project run
  #   without asking, anything else still asks.
  # - Read-only commands and builds are allowed so they do not ask either.
  # - ~/.claude (rules, skills, settings of the normal Claude config) is
  #   outside the project, so reading it asked every time. Allow reads
  #   there and in /nix/store, where those rules and skills point, but not
  #   the login credentials.
  settingsFile = pkgs.writeText "claude-local-settings.json" (
    builtins.toJSON {
      permissions = {
        defaultMode = "acceptEdits";
        disableAutoMode = "disable";
        allow = cfg.allowedTools ++ [
          "Read(~/.claude/**)"
          "Read(//nix/store/**)"
        ];
        deny = [ "Read(~/.claude/.credentials.json)" ];
      };
    }
  );

  # Context window per model, as a shell `case`. Claude Code does not know
  # these model names and assumes 1M tokens, so it never compacts and the
  # session dies with "Prompt is too long" once llama.cpp's window is full.
  # Claude Code accepts no window under 100k and keeps 20k of it for the
  # reply, so a smaller model gets a 100k window and a compaction
  # percentage that fires at (size - 20k): 44k for a 64k model, leaving
  # room for the next turn and the summary.
  contextCases = lib.concatStrings (
    lib.mapAttrsToList (
      name: size:
      let
        small = size < 100000;
        window = if small then 100000 else size;
        pct = if small then toString ((size - 20000) * 100 / 80000) else "''";
        # Compaction runs between turns, so one turn that reads several
        # big files can still overflow: cap each Read at a twelfth of the
        # window (8k tokens at 96k) and let the model page through bigger
        # files. With a sixth, runs on large repositories filled the
        # window by reading whole 12k-token files.
        read = toString (size / 12);
      in
      ''
        ${lib.escapeShellArg name}) window=${toString window} pct=${pct} read=${read} ;;
      ''
    ) cfg.contextWindows
  );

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

      # CLAUDE_LOCAL_CONFIG_DIR points one run at a test config folder (the
      # eval suite uses it to compare what context the model gets).
      export CLAUDE_CONFIG_DIR="''${CLAUDE_LOCAL_CONFIG_DIR:-$HOME/.claude-local}"
      mkdir -p "$CLAUDE_CONFIG_DIR"
      # Skip the first-run login and theme screens.
      if [ ! -e "$CLAUDE_CONFIG_DIR/.claude.json" ]; then
        echo '{"hasCompletedOnboarding": true}' > "$CLAUDE_CONFIG_DIR/.claude.json"
      fi

      # CLAUDE_LOCAL_URL points one run at another server, for example a
      # llama-server started by hand to test flags.
      export ANTHROPIC_BASE_URL="''${CLAUDE_LOCAL_URL:-${cfg.url}}"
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
      # Compact before the server's context window fills up.
      window=""
      pct=""
      read=""
      case "$model" in
      ${contextCases}esac
      if [ -n "$read" ] && [ -z "''${CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS:-}" ]; then
        export CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS="$read"
      fi
      if [ -n "$window" ] && [ -z "''${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" ]; then
        export CLAUDE_CODE_AUTO_COMPACT_WINDOW="$window"
        if [ -n "$pct" ]; then
          export CLAUDE_AUTOCOMPACT_PCT_OVERRIDE="$pct"
        fi
      fi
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
      # Only the tools a local agent uses. The rest (subagents, cron,
      # workflows, worktrees, skills, web search) added about 15k tokens of
      # descriptions to every request: 19k before the first message, 4k
      # without them. A list of the tools to keep, not of those to remove,
      # so tools added by a new Claude Code release stay out too.
      exec claude --settings ${settingsFile} --tools ${lib.escapeShellArg (lib.concatStringsSep "," cfg.tools)} "$@"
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

  # One prompt in, one answer out, straight to llama-swap: no Claude Code
  # agent, for small text chores (summarize, reword, name, classify).
  askLocal = pkgs.writeShellApplication {
    name = "ask-local";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gnugrep
      pkgs.jq
    ];
    text = ''
      url=${lib.escapeShellArg cfg.url}
      key_file=${lib.escapeShellArg cfg.apiKeyFile}
      default_model=${lib.escapeShellArg cfg.askModel}
    ''
    + builtins.readFile ./local-llm/ask-local.sh;
  };
in
{
  options.localLlm = {
    enable = lib.mkEnableOption "claude-local, Claude Code against the self-hosted LLMs";

    delegateRule.enable =
      lib.mkEnableOption "the delegate-local rule and skill, which tell Claude sessions to hand work to the local model"
      // {
        default = true;
      };

    overnight.enable = lib.mkEnableOption ''
      the llm-overnight user service, which runs the overnight test queue
      (docs/local-llm/eval/overnight.sh) of the night that
      ~/.local/share/local-llm-eval/overnight/current points to. It starts
      again after a reboot (with linger) until the queue is finished'';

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
      default = "qwen4-35b-a3b";
      description = ''
        Default model (Qwen4 MoE, best quality and fast). CLAUDE_LOCAL_MODEL
        or `claude-local-task -m` override it, for example with another model name.
      '';
    };

    askModel = lib.mkOption {
      type = lib.types.str;
      default = "qwen4";
      # Same model as claude-local, so llama-swap does not swap models
      # between the two.
      description = "Default model of `ask-local` (for short text chores).";
    };

    contextWindows = lib.mkOption {
      type = lib.types.attrsOf lib.types.ints.positive;
      # Same sizes as `contextSize` in hosts/desktop/configuration.nix.
      default = {
        qwen = 131072;
        "qwen4-35b-a3b" = 131072;
        qwen4 = 131072;
        gpt-oss-20b = 131072;
        gpt-oss = 131072;
        minicpm5-15b-a2_5b = 131072;
        minicpm5 = 131072;
      };
      description = ''
        Context window (tokens) of each model name, matching the
        server's `contextSize`. claude-local exports it as
        CLAUDE_CODE_AUTO_COMPACT_WINDOW so Claude Code compacts in time.
      '';
    };

    tools = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "Bash"
        "Read"
        "Edit"
        "Write"
        "WebFetch"
      ];
      description = ''
        The only Claude Code tools claude-local offers the model, so the
        descriptions of the others do not take its context. WebFetch is for
        research runs; WebSearch runs on Anthropic's servers and never
        works here.
      '';
    };

    allowedTools = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "Bash(git status:*)"
        "Bash(git diff:*)"
        "Bash(git log:*)"
        "Bash(git show:*)"
        "Bash(ls:*)"
        "Bash(cat:*)"
        "Bash(head:*)"
        "Bash(tail:*)"
        "Bash(wc:*)"
        "Bash(grep:*)"
        "Bash(rg:*)"
        "Bash(find:*)"
        "Bash(jq:*)"
        "Bash(diff:*)"
        "Bash(sort:*)"
        "Bash(uniq:*)"
        # Briefs ask for `just check`; a -p run cannot approve anything,
        # so without these every check was refused (Harbor pilot,
        # 2026-12-14). `git -C` stays out: a prefix rule would allow push.
        "Bash(just check:*)"
        "Bash(just --list:*)"
        "Bash(nix eval:*)"
        "Bash(nix build:*)"
        "Bash(nix fmt:*)"
        "Bash(nix flake show:*)"
        "Bash(nix flake metadata:*)"
        "Bash(nix derivation show:*)"
        "Bash(nix-instantiate --parse:*)"
        "Bash(nix-instantiate --eval:*)"
        "Bash(deadnix:*)"
        "Bash(statix check:*)"
        "Bash(cargo check:*)"
        "Bash(cargo build:*)"
        "Bash(cargo clippy:*)"
        "Bash(cargo fmt:*)"
        "Bash(cargo test:*)"
        "Bash(cargo tree:*)"
      ];
      description = "Permission allow rules for claude-local sessions.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      claudeLocal
      claudeLocalTask
      askLocal
    ];

    # With delegateRule on, every Claude session on this host considers handing mechanical edits to
    # the local model: the rule (always loaded, short) points to the skill
    # (loaded on demand, with the details). claude-local sessions do not see
    # either, because they use their own config dir.
    # The commands above stay available by hand when it is off.
    programs.claude-code = lib.mkIf cfg.delegateRule.enable {
      skills.delegate-local = ./local-llm/delegate-local-skill.md;
      rules.delegate-local = ./local-llm/delegate-local-rule.md;
    };

    # Started by hand (see docs/local-llm/README.md, Overnight runs); after
    # a reboot it starts again on its own while the `current` link exists,
    # and the queue resumes from its first unfinished step. The script runs
    # from the working tree, so queue steps can change while it runs.
    systemd.user.services.llm-overnight = lib.mkIf cfg.overnight.enable {
      Unit = {
        Description = "Overnight local-LLM test queue";
        ConditionPathExists = "%h/.local/share/local-llm-eval/overnight/current";
      };
      Service = {
        ExecStart = "%h/nixos-config/docs/local-llm/eval/overnight.sh %h/.local/share/local-llm-eval/overnight/current";
        Restart = "on-failure";
        RestartSec = 60;
        TimeoutStopSec = 180;
        # User services get a bare PATH; the scripts need the user's tools.
        Environment = "PATH=/run/wrappers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
