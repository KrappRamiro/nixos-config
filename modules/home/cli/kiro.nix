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

      # The claude-skills mirror ships ~450 skills. kiro-cli's skill://
      # resource uses progressive disclosure: only each skill's frontmatter
      # (name + description) sits in the system prompt so the model knows a
      # skill exists; the full SKILL.md body is loaded only when the skill
      # activates. But 450 descriptions is still ~257 KB (~64k tokens) of
      # fixed per-turn cost, re-sent on every message — and most are
      # marketing/finance/clinical/board skills irrelevant to this machine's
      # work (client DR: Terraform/OpenTofu, GitLab CI, AWS, Nix, plus
      # general engineering/research). So we mount an explicit allowlist
      # instead of every directory. Trims the descriptions block ~86%
      # (257 KB -> ~37 KB). To add a skill back, add its exact mirror dir
      # name here; `skillNames` intersects this list with what the mirror
      # actually ships, so a name that disappears upstream just drops out
      # rather than breaking the build.
      allowedSkills = [
        # NOTE: the AWS skills (aws-cdk, aws-serverless, aws-observability,
        # aws-sdk-*, signing-in-to-aws, launch-with-aws, etc.) are NOT in
        # this list because they are NOT part of the claude-skills mirror —
        # they're installed as real files under ~/.kiro/skills/ by the
        # aws-mcp server / `aws agent-toolkit`, out of Nix's control. Listing
        # them here would be a no-op (the intersection below drops them).
        # Manage those with `aws agent-toolkit add-skill/remove-skill`.
        #
        # --- IaC / infra / platform (from the mirror) ---
        "terraform-patterns" "kubernetes-operator" "helm-chart-builder"
        "docker-development" "ci-cd-pipeline-builder" "monorepo-navigator"
        "git-worktree-manager" "env-secrets-manager" "secrets-vault-manager"
        "dependency-auditor" "observability-designer" "slo-architect"
        "incident-commander" "incident-response" "runbook-generator"
        "chaos-engineering" "feature-flags-architect" "migration-architect"
        "aws-solution-architect"
        # --- engineering core ---
        "senior-devops" "senior-backend" "senior-architect" "code-reviewer"
        "pr-review-expert" "adversarial-reviewer"
        "named-persona-adversarial-review" "karpathy-coder" "karpathy-check"
        "zero-hallucination-coder" "minimalist" "strict-api" "tdd" "tdd-guide"
        "coverage" "database-designer" "database-schema-designer"
        "sql-database-assistant" "snowflake-development" "performance-profiler"
        "tech-debt-tracker" "tech-stack-evaluator"
        # --- meta: authoring/auditing skills & MCP ---
        "mcp-server-builder" "write-a-skill" "skill-tester"
        "skill-security-auditor" "plugin-audit"
        # --- security ---
        "cloud-security" "security-pen-testing" "senior-secops"
        "senior-security" "threat-detection" "red-team"
        # --- research / docs / workflow ---
        "deep-research" "research-summarizer" "changelog-generator"
        "codebase-onboarding" "spec-driven-workflow" "spec-to-repo"
        "handoff" "reflect" "grill-me" "grill-with-docs" "self-eval"
        # --- frontend / design / UX ---
        "senior-frontend" "senior-fullstack" "senior-qa" "devops-engineer"
        "design-system" "ui-design-system" "ux-researcher-designer"
        "a11y-audit" "apple-hig-expert" "epic-design" "landing-page-generator"
        "markdown-html-orchestrator" "md-document" "md-review" "md-slides"
        "demo-video" "full-page-screenshot" "interview-system-designer"
        # --- other cloud providers (occasional cross-cloud work) ---
        "azure-cloud-architect" "gcp-cloud-architect"
      ];

      availableSkillDirs = builtins.attrNames (
        lib.filterAttrs (_: type: type == "directory") (builtins.readDir geminiSkillsDir)
      );
      # Intersection: only mount allowlisted skills that still exist in the
      # mirror. (README/TEMPLATE are excluded implicitly — they're not in
      # allowedSkills.)
      skillNames = builtins.filter (name: builtins.elem name availableSkillDirs) allowedSkills;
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
      # non-account-specific servers. Split into "core" (loaded by the
      # global default agent) and "heavy" (browser automation, loaded
      # only by the dedicated `browser` agent). chrome-devtools and
      # playwright each inject dozens of large tool schemas into the
      # system prompt on every request; keeping them out of the default
      # agent is the single biggest per-turn token saving here, since the
      # tool-definition block is re-sent every message whether used or not.
      coreMcpServers = {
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

      # Heavy browser-automation servers, loaded only by the `browser`
      # agent (see below). Invoke with `kiro-cli --agent browser` when you
      # actually need Chrome/Playwright driving.
      browserMcpServers = {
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
      };

      # The full set still goes into ~/.kiro/settings/mcp.json so any
      # agent (or an ad-hoc session) can reference any server by name.
      # What changes per-agent is which of these the agent actually
      # activates via its own `mcpServers`/`includeMcpJson`.
      mcpServers = coreMcpServers // browserMcpServers;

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
        # Load exactly the core servers — not the browser ones. Setting
        # includeMcpJson=false stops kiro-cli from folding the entire
        # mcp.json (which includes chrome-devtools/playwright) into this
        # agent's tool block on every request.
        mcpServers = coreMcpServers;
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
          # NOTE: the global steering glob
          # (file://~/.kiro/steering/**/*.md) is deliberately NOT here.
          # A resource glob force-includes every match in the system
          # prompt on every turn, ignoring each file's `inclusion:`
          # front-matter — that's what made the large client DR docs
          # (~40k chars combined) get re-sent on every message. They now
          # carry `inclusion: fileMatch` and are picked up by kiro-cli's
          # native steering mechanism only when a matching file (.tf,
          # .tofu, .gitlab-ci.yml, Makefile, or a path under client/) is
          # in context. git-workflow.md has no front-matter, so it stays
          # always-on via the native mechanism (it's tiny, ~240 bytes).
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
        includeMcpJson = false;
        model = null;
        permissions.rules = [ ];
      };

      # Dedicated browser-automation agent. Same base prompt and rules as
      # nix-default, but loads the heavy chrome-devtools/playwright
      # servers that were pulled out of the default. Invoke explicitly:
      #   kiro-cli --agent browser
      # so their large tool schemas only cost tokens when you actually
      # need a browser driven.
      browserAgent = defaultAgent // {
        name = "browser";
        description = "Browser-automation agent (chrome-devtools + playwright), kept out of the default to save per-turn tokens";
        mcpServers = coreMcpServers // browserMcpServers;
      };
    in
    {
      home.packages = [ pkgs.kiro-cli ];

      home.file = skillFiles // {
        ".kiro/settings/mcp.json".source =
          jsonFormat.generate "kiro-mcp.json" { mcpServers = mcpServers; };

        ".kiro/agents/nix-default.json".source =
          jsonFormat.generate "kiro-nix-default-agent.json" defaultAgent;

        ".kiro/agents/browser.json".source =
          jsonFormat.generate "kiro-browser-agent.json" browserAgent;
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
