{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
{
  options.kiro-cli.enable = lib.mkEnableOption "Kiro CLI";

  config = lib.mkIf config.kiro-cli.enable (
    let
      jsonFormat = pkgs.formats.json { };

      # claude-skills-nix (same flake input the claude module uses for its 88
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
        "terraform-patterns"
        "kubernetes-operator"
        "helm-chart-builder"
        "docker-development"
        "ci-cd-pipeline-builder"
        "monorepo-navigator"
        "git-worktree-manager"
        "env-secrets-manager"
        "secrets-vault-manager"
        "dependency-auditor"
        "observability-designer"
        "slo-architect"
        "incident-commander"
        "incident-response"
        "runbook-generator"
        "chaos-engineering"
        "feature-flags-architect"
        "migration-architect"
        "aws-solution-architect"
        # --- engineering core ---
        "senior-devops"
        "senior-backend"
        "senior-architect"
        "code-reviewer"
        "pr-review-expert"
        "adversarial-reviewer"
        "named-persona-adversarial-review"
        "karpathy-coder"
        "karpathy-check"
        "zero-hallucination-coder"
        "minimalist"
        "strict-api"
        "tdd"
        "tdd-guide"
        "coverage"
        "database-designer"
        "database-schema-designer"
        "sql-database-assistant"
        "snowflake-development"
        "performance-profiler"
        "tech-debt-tracker"
        "tech-stack-evaluator"
        # --- meta: authoring/auditing skills & MCP ---
        "mcp-server-builder"
        "write-a-skill"
        "skill-tester"
        "skill-security-auditor"
        "plugin-audit"
        # --- security ---
        "cloud-security"
        "security-pen-testing"
        "senior-secops"
        "senior-security"
        "threat-detection"
        "red-team"
        # --- research / docs / workflow ---
        "deep-research"
        "research-summarizer"
        "changelog-generator"
        "codebase-onboarding"
        "spec-driven-workflow"
        "spec-to-repo"
        "handoff"
        "reflect"
        "grill-me"
        "grill-with-docs"
        "self-eval"
        # --- frontend / design / UX ---
        "senior-frontend"
        "senior-fullstack"
        "senior-qa"
        "devops-engineer"
        "design-system"
        "ui-design-system"
        "ux-researcher-designer"
        "a11y-audit"
        "apple-hig-expert"
        "epic-design"
        "landing-page-generator"
        "markdown-html-orchestrator"
        "md-document"
        "md-review"
        "md-slides"
        "demo-video"
        "full-page-screenshot"
        "interview-system-designer"
        # --- other cloud providers (occasional cross-cloud work) ---
        "azure-cloud-architect"
        "gcp-cloud-architect"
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
      # the claude module works around (see claude/plugins.nix for the full explanation):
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

      # Parity subset of the claude module's mcpServers: the general-purpose,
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
          args = [
            "-y"
            "@upstash/context7-mcp"
          ];
          transport = "stdio";
        };
        # Notion's official remote MCP server (parity with the claude module's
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
          args = [
            "-y"
            "chrome-devtools-mcp@latest"
            "--executablePath"
            "${pkgs.chromium}/bin/chromium"
          ];
          transport = "stdio";
        };
        playwright = {
          command = "${pkgs.nodejs}/bin/npx";
          args = [
            "-y"
            "@playwright/mcp@latest"
            "--executable-path"
            "${pkgs.chromium}/bin/chromium"
          ];
          transport = "stdio";
        };
      };

      # Custom global default agent: a strict superset of kiro-cli's
      # built-in kiro_default (same prompt and resources, reproduced from
      # `kiro-cli agent create --from kiro_default`) plus the same
      # tool-agnostic rule files the claude module injects via `rules`. The
      # existing ~/.kiro/steering/**/*.md resource is left untouched
      # (still client-specific, still global) — that's a separate
      # decision pending review, not something this parity pass changes.
      defaultAgent = {
        name = "nix-default";
        description = "Home-manager-managed default agent (parity with the claude module's global rules)";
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
          # .tofu, .gitlab-ci.yml, Makefile, or a path in a client repo) is
          # in context. git-workflow.md has no front-matter, so it stays
          # always-on via the native mechanism (it's tiny, ~240 bytes).
          "file://${./claude/claude_code_skills/google-dev-style.md}"
          "file://${./claude/claude_code_rules/aws-agent-rules.md}"
          "file://${./claude/claude_code_skills/skill-selection-guide.md}"
          "file://${./claude/claude_code_skills/runbook-writing-style.md}"
        ];
        # use_aws.autoAllowReadonly is still a valid CLI 3.0 knob (it's an
        # MCP/aws tool-specific setting, not a shell/fs rule), so it stays
        # in toolsSettings. Everything that used to live here for
        # write.allowedPaths / write.deniedPaths / web_fetch.trusted has
        # moved into `permissions.rules` below — in CLI 3.0 the shell/fs/web
        # knobs of toolsSettings are deprecated in favour of the
        # capability-based permissions model. See
        # https://kiro.dev/docs/permissions.md and
        # https://kiro.dev/docs/custom-agents/configuration-reference.md
        toolsSettings = {
          use_aws = {
            autoAllowReadonly = true;
          };
        };
        includeMcpJson = false;
        model = null;

        # Capability-based auto-approval (CLI 3.0). Goal: stop per-action
        # prompts for the day-to-day tooling on this machine while keeping
        # destructive shell ops and secret files gated. Evaluation is
        # deny-overrides (deny > ask > allow), so the deny rules at the end
        # always win over the broad allows above them regardless of order.
        # Kiro-scope invariants still apply on top of this and cannot be
        # overridden: writes to ~/.kiro/settings, .kiro/settings and
        # ~/.kiro/workspace-roots are always denied, and .git/**,
        # .kiro/agents/**, .kiro/hooks/** and .kiroignore always ask.
        permissions.rules = [
          # Reads: allow everywhere except secret material.
          {
            capability = "fs_read";
            effect = "allow";
          }

          # Writes: only the roots this machine actually works in
          # (migrated from the old toolsSettings.write.allowedPaths). Client
          # repos live under ~/dev; their directory names must not appear in
          # this repo, so the whole ~/dev tree is allowed.
          {
            capability = "fs_write";
            match = [
              "~/nixos-config/**"
              "~/dev/**"
              "~/.kiro/**"
              "~/.config/**"
            ];
            effect = "allow";
          }

          # Common, low-risk commands run constantly during DR-migration
          # and Nix work. Shell patterns support only `*` (no `**`/`?`),
          # and compound commands are split on ; && || | and matched
          # per-sub-command, so these prefixes can't be used to smuggle an
          # untrusted second command.
          {
            capability = "shell";
            match = [
              "git *"
              "glab *"
              "gh *"
              "terraform *"
              "tofu *"
              "just *"
              "nix *"
              "nixos-rebuild *"
              "home-manager *"
              "npm *"
              "npx *"
              "uv *"
              "uvx *"
              # Python dev: type-checking, linting/formatting, tests,
              # non-mutating package inspection. All read/analyze only —
              # they don't touch infra or install into the environment
              # (bare `pip install` is intentionally NOT here; it mutates
              # the env, so it still prompts. uv/uvx above cover the
              # project-scoped installs this machine actually uses).
              "python *"
              "python3 *"
              "pytest *"
              "ruff *"
              "mypy *"
              "pyright *"
              "black *"
              "isort *"
              "flake8 *"
              "pylint *"
              "tox *"
              "coverage *"
              "pip list*"
              "pip show*"
              "pip freeze*"
              "pip check*"
              "poetry run *"
              "poetry check*"
              "poetry show*"
              # File inspection / navigation — read-only.
              "ls *"
              "cat *"
              "grep *"
              "rg *"
              "fd *"
              "eza *"
              "head *"
              "tail *"
              "wc *"
              "diff *"
              "tree *"
              "echo *"
              "which *"
              "type *"
              "file *"
              "stat *"
              "du *"
              "df *"
              "jq *"
              "yq *"
              "sort *"
              "uniq *"
              "cut *"
              "awk *"
              # NOTE: `find`, `sed`, `docker`, `kubectl` and `aws` are NOT
              # broadly allowed here — each has destructive subcommands
              # (`find -delete`, `sed -i`, `docker system prune`,
              # `kubectl delete`, `aws s3 rm`) that a base-command `*`
              # allow can't carve back out. They're routed through the
              # `ask` tier below so their read-only uses still prompt once
              # rather than running silently. Their safe read-only forms
              # (`kubectl get`, `aws s3 ls`, `docker ps`, `find -name`)
              # are enumerated as allows instead.
              "kubectl get*"
              "kubectl describe*"
              "kubectl logs*"
              "kubectl config*"
              "kubectl top*"
              "kubectl explain*"
              "docker ps*"
              "docker images*"
              "docker logs*"
              "docker inspect*"
              "docker version*"
              "docker compose ls*"
              "aws s3 ls*"
              "aws sts get-caller-identity*"
              "find * -name *"
              "find * -type *"
              "find * -iname *"
            ];
            effect = "allow";
          }

          # Web access: allow generally (replaces the old regex-based
          # web_fetch.trusted allowlist, which was the pre-3.0 model).
          {
            capability = "web_fetch";
            effect = "allow";
          }
          {
            capability = "web_search";
            effect = "allow";
          }

          # --- Denies (win over every allow above) ---

          # Destructive / privilege-escalating shell — hard-blocked. These
          # are things the agent should essentially never run unattended;
          # `deny` blocks outright (it does not prompt). `rm` is denied for
          # any recursive OR force form and in any flag order (`rm -rf`,
          # `rm -fr`, `rm -r`, `rm -f`, `rm --recursive`, `rm --force`);
          # a plain `rm file` still prompts via the catch-all `rm *` in the
          # ask tier rather than being blocked.
          {
            capability = "shell";
            match = [
              "rm -r*"
              "rm -f*"
              "rm --recursive*"
              "rm --force*"
              "sudo *"
              "doas *"
              "git push --force*"
              "git push -f*"
              "git reset --hard*"
              "git clean -f*"
            ];
            effect = "deny";
          }

          # Mutating-but-legitimate commands — prompt instead of blocking.
          # This is the deliberate design: the base commands above are
          # allowed broadly for their safe/read-only forms, and every
          # destructive verb is routed here so it prompts once. `ask` beats
          # `allow` under deny-overrides, so e.g. `git push*` prompts even
          # though `git *` is allowed. Covers: terraform/tofu state changes
          # (live DR infra), all destructive git verbs (including the
          # refspec force-push `git push origin +branch` and
          # `--force-with-lease`, which the deny prefixes above can't
          # catch), env-mutating installs, in-place/deleting file edits,
          # and destructive docker/kubectl/aws verbs. Anything not matched
          # by an allow, ask or deny rule already prompts by default — the
          # broad `aws */docker */kubectl *` entries here exist so their
          # NON-enumerated (i.e. potentially destructive) subcommands are
          # explicitly gated rather than relying on that default.
          {
            capability = "shell";
            match = [
              # terraform / tofu state changes
              "terraform apply*"
              "terraform destroy*"
              "terraform import*"
              "terraform state rm*"
              "terraform state mv*"
              "terraform taint*"
              "tofu apply*"
              "tofu destroy*"
              "tofu import*"
              "tofu state rm*"
              "tofu state mv*"
              "tofu taint*"
              # env-mutating installs
              "pip install*"
              "pip3 install*"
              # destructive git verbs (base `git *` is allowed above)
              "git push*"
              "git reset*"
              "git rebase*"
              "git checkout -f*"
              "git branch -D*"
              "git branch -d*"
              "git stash clear*"
              "git stash drop*"
              "git worktree remove*"
              "git tag -d*"
              "git rm*"
              "git filter-branch*"
              "git update-ref -d*"
              # in-place / deleting file edits (else they bypass fs_write)
              "sed -i*"
              "find * -delete*"
              "find * -exec*"
              "find * -execdir*"
              # catch-all rm (recursive/force forms are hard-denied above)
              "rm *"
              # destructive container / cluster / cloud verbs. These broad
              # entries gate every non-read-only subcommand of these tools.
              "docker *"
              "kubectl *"
              "aws *"
            ];
            effect = "ask";
          }

          # Never auto-write secrets or Terraform state (migrated from the
          # old toolsSettings.write.deniedPaths, plus keys/pem).
          {
            capability = "fs_write";
            match = [
              "**/.env"
              "**/.env.*"
              "**/secrets/**"
              "**/*.tfstate"
              "**/*.tfstate.*"
              "**/*.pem"
              "**/*.key"
            ];
            effect = "deny";
          }

          # And don't silently read secret material either. Includes
          # tfstate: it's write-denied above, but state files hold
          # plaintext secrets so reading them must be gated too.
          {
            capability = "fs_read";
            match = [
              "**/.env"
              "**/.env.*"
              "**/secrets/**"
              "**/*.pem"
              "**/*.key"
              "**/*.tfstate"
              "**/*.tfstate.*"
            ];
            effect = "deny";
          }
        ];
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
      home = {
        packages = [ pkgs.kiro-cli ];

        file = skillFiles // {
          # Global mcp.json is what the Kiro IDE loads for every session, and
          # it counts every enabled tool toward its limit (warns above 50). Keep
          # only the core servers here; browserAgent declares the browser
          # servers itself.
          ".kiro/settings/mcp.json".source = jsonFormat.generate "kiro-mcp.json" {
            mcpServers = coreMcpServers;
          };

          ".kiro/agents/nix-default.json".source =
            jsonFormat.generate "kiro-nix-default-agent.json" defaultAgent;

          ".kiro/agents/browser.json".source = jsonFormat.generate "kiro-browser-agent.json" browserAgent;
        };

        # ~/.kiro/settings.json holds mutable app state (theme, keybindings,
        # etc.) that kiro-cli itself writes at runtime, so — like
        # ~/.claude.json in the claude module: it can't be a read-only nix store
        # symlink. Patch just the defaultAgent key via activation instead.
        activation.kiroConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          KIRO_SETTINGS="$HOME/.kiro/settings.json"
          if [ -f "$KIRO_SETTINGS" ]; then
            ${pkgs.jq}/bin/jq '."chat.defaultAgent" = "nix-default"' \
              "$KIRO_SETTINGS" > "$KIRO_SETTINGS.tmp" \
              && mv "$KIRO_SETTINGS.tmp" "$KIRO_SETTINGS"
          else
            echo '{"chat.defaultAgent": "nix-default"}' > "$KIRO_SETTINGS"
          fi
        '';
      };

    }
  );
}
