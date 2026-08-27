{
  lib,
  config,
  pkgs,
  inputs,
  ...
}: {
  options.kiro-cli.enable = lib.mkEnableOption "Kiro CLI";

  config = lib.mkIf config.kiro-cli.enable (
    let
      jsonFormat = pkgs.formats.json { };

      # claude-skills-nix (same flake input claude.nix uses for its 88
      # skill plugins) ships a pre-flattened mirror at .gemini/skills/:
      # one directory per skill, each holding exactly SKILL.md (+
      # references/ etc.), byte-identical to the copy bundled inside each
      # plugin. That's already the exact layout kiro-cli's skill://
      # resources expect (.kiro/skills/<name>/SKILL.md), so no repackaging
      # is needed — just symlink every skill dir straight in.
      geminiSkillsDir = "${inputs.claude-skills}/.gemini/skills";
      # README/ and TEMPLATE/ aren't skills — they're the repo's own
      # persona-authoring meta-docs (an index and a fill-in-the-blank
      # template), symlinked into .gemini/skills/ alongside the real ones.
      skillNames = builtins.filter (name: name != "README" && name != "TEMPLATE") (
        builtins.attrNames (
          lib.filterAttrs (_: type: type == "directory") (builtins.readDir geminiSkillsDir)
        )
      );
      skillFiles = lib.listToAttrs (
        map (name: {
          name = ".kiro/skills/${name}";
          value.source = "${geminiSkillsDir}/${name}";
        }) skillNames
      );

      # Same SigV4-vs-SSO-session credential bug that mcpAwsWrapper in
      # claude.nix works around (see that file for the full explanation):
      # botocore prefers the profile's sso_session over static credentials
      # from `assume ... --export`, so env vars have to bypass profile
      # resolution entirely. Duplicated here (not shared) because kiro-cli
      # and Claude Code manage their MCP config independently.
      mcpAwsWrapper = pkgs.writeShellScript "kiro-mcp-aws-wrapper" ''
        PROFILE="''${AWS_PROFILE:-default}"
        CREDS_FILE="$HOME/.aws/credentials"
        section() {
          awk -v p="[$PROFILE]" -v k="$1" \
            '$0==p{f=1;next} /^\[/{f=0} f && $1==k{print $3}' "$CREDS_FILE"
        }
        export AWS_ACCESS_KEY_ID="$(section aws_access_key_id)"
        export AWS_SECRET_ACCESS_KEY="$(section aws_secret_access_key)"
        export AWS_SESSION_TOKEN="$(section aws_session_token)"
        if [ -z "$AWS_ACCESS_KEY_ID" ]; then
          echo "No credentials found for profile '$PROFILE' in $CREDS_FILE." >&2
          echo "Run: assume $PROFILE --export" >&2
          exit 1
        fi
        exec ${pkgs.uv}/bin/uvx mcp-proxy-for-aws@latest \
          https://aws-mcp.us-east-1.api.aws/mcp \
          --metadata INSTALL_SOURCE=aws-cli
      '';

      # Parity subset of claude.nix's mcpServers: the general-purpose,
      # non-account-specific servers. Cloudflare/Notion/Redmine are left
      # out for now since they're heavier (OAuth flows, work-specific
      # instructions) and weren't asked for.
      mcpServers = {
        aws-mcp = {
          command = toString mcpAwsWrapper;
          transport = "stdio";
        };
        nixos = {
          command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
          transport = "stdio";
        };
        context7 = {
          command = "${pkgs.nodejs}/bin/npx";
          args = [ "-y" "@upstash/context7-mcp" ];
          transport = "stdio";
        };
        chrome-devtools = {
          command = "${pkgs.nodejs}/bin/npx";
          args = [ "-y" "chrome-devtools-mcp@latest" "--executablePath" "${pkgs.chromium}/bin/chromium" ];
          transport = "stdio";
        };
        playwright = {
          command = "${pkgs.nodejs}/bin/npx";
          args = [ "-y" "@playwright/mcp@latest" "--executable-path" "${pkgs.chromium}/bin/chromium" ];
          transport = "stdio";
        };
        # Notion's official remote MCP server (parity with claude.nix's
        # `notion` server). Unlike the stdio servers above, a remote MCP
        # server in kiro-cli is declared with `url` and no `command` — the
        # presence of `url` is what marks it remote, so there's no
        # `transport`/`type` key (kiro-cli 2.18.1 rejects those for HTTP
        # servers; see https://kiro.dev/docs/mcp/configuration.md). Notion
        # supports Dynamic Client Registration, so kiro-cli runs the OAuth
        # browser flow on first use with no clientId/secret needed — the
        # same in-app login Claude Code's http-type `notion` server does.
        # Re-auth with `/mcp auth`, clear with `/mcp logout`.
        notion = {
          url = "https://mcp.notion.com/mcp";
        };
      };

      # Custom global default agent: a strict superset of kiro-cli's
      # built-in kiro_default (same prompt and resources, reproduced from
      # `kiro-cli agent create --from kiro_default`) plus the same
      # tool-agnostic rule files claude.nix injects via `rules`. The
      # existing ~/.kiro/steering/**/*.md resource is left untouched
      # (still client-specific, still global) — that's a separate
      # decision pending review, not something this parity pass changes.
      defaultAgent = {
        name = "nix-default";
        description = "Home-manager-managed default agent (parity with claude.nix's global rules)";
        prompt = builtins.readFile ./kiro_default_agent_prompt.md;
        mcpServers = { };
        tools = [ "*" ];
        toolAliases = { };
        allowedTools = [
          "read"
          "write"
          "shell"
          "grep"
          "glob"
          "code"
          "web_search"
          "web_fetch"
          "knowledge"
          "subagent"
          "todo_list"
          "@*"
        ];
        resources = [
          "file://AmazonQ.md"
          "file://AGENTS.md"
          "file://README.md"
          "skill://.kiro/skills/*/SKILL.md"
          "skill://${config.home.homeDirectory}/.kiro/skills/*/SKILL.md"
          "file://${config.home.homeDirectory}/.kiro/steering/**/*.md"
          "file://${./claude_code_rules/google-dev-style.md}"
          "file://${./claude_code_rules/aws-agent-rules.md}"
          "file://${./claude_code_rules/skill-selection-guide.md}"
          "file://${./claude_code_rules/runbook-writing-style.md}"
        ];
        toolsSettings = {
          write = {
            allowedPaths = [
              "~/nixos-config/**"
              "~/dev/client/**"
              "~/.kiro/**"
              "~/.config/**"
            ];
            deniedPaths = [
              "**/.env"
              "**/secrets/**"
              "**/*.tfstate"
              "**/*.tfstate.*"
            ];
          };
          use_aws = {
            autoAllowReadonly = true;
          };
          web_fetch = {
            trusted = [
              ".*docs\\.aws\\.amazon\\.com.*"
              ".*registry\\.terraform\\.io.*"
              ".*nixos\\.org.*"
              ".*search\\.nixos\\.org.*"
              ".*nix\\.dev.*"
              ".*developer\\.hashicorp\\.com.*"
            ];
          };
        };
        includeMcpJson = true;
        model = null;
        permissions.rules = [ ];
      };
    in
    {
      home.packages = [ pkgs.kiro-cli ];

      home.file = skillFiles // {
        ".kiro/settings/mcp.json".source =
          jsonFormat.generate "kiro-mcp.json" { mcpServers = mcpServers; };

        ".kiro/agents/nix-default.json".source =
          jsonFormat.generate "kiro-nix-default-agent.json" defaultAgent;
      };

      # ~/.kiro/settings.json holds mutable app state (theme, keybindings,
      # etc.) that kiro-cli itself writes at runtime, so — like
      # ~/.claude.json in claude.nix — it can't be a read-only nix store
      # symlink. Patch just the defaultAgent key via activation instead.
      home.activation.kiroConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
        KIRO_SETTINGS="$HOME/.kiro/settings.json"
        if [ -f "$KIRO_SETTINGS" ]; then
          ${pkgs.jq}/bin/jq '."chat.defaultAgent" = "nix-default"' \
            "$KIRO_SETTINGS" > "$KIRO_SETTINGS.tmp" \
            && mv "$KIRO_SETTINGS.tmp" "$KIRO_SETTINGS"
        else
          echo '{"chat.defaultAgent": "nix-default"}' > "$KIRO_SETTINGS"
        fi
      '';
    }
  );
}
