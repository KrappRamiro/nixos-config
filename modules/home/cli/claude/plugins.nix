# Marketplaces and plugins.
# Every enabled plugin puts its skill and subagent descriptions into the
# context of every session, so only general-purpose plugins stay always on
# (claude.plugins.alwaysOn). Domain plugins are grouped by use case in
# claude.plugins.groups and turned on per host with claude.plugins.enabledGroups.
# A group left out is written as `false`, so a project can still turn one of
# its plugins on in its own .claude/settings.json, for example:
#   { "enabledPlugins": { "frontend-design@claude-plugins-official-nix": true } }
#
# Plugin IDs follow "<directory-name>@<marketplace-name>". To find the
# directory name, look at the plugins/ folder of the marketplace repo.
#
# The lists are set in `config`, not as option defaults, so a host adds to
# them instead of replacing them. To drop a default, use lib.mkForce on the
# whole list, or on one group.
{
  lib,
  config,
  inputs,
  ...
}:
let
  cfg = config.claude.plugins;

  disabledGroups = lib.filterAttrs (name: _: !(lib.elem name cfg.enabledGroups)) cfg.groups;
  disabledPluginGroupsRule = ''
    # Disabled Claude Code plugin groups

    The user installed the plugin groups below but keeps them off by
    default to save context, and relies on you to remember they exist.

    At the start of every new task, check the task against this list.
    If it matches a group whose skills aren't available in this session,
    the first thing you say must be a one-line notice, before any other
    answer or plan, for example:

    > The **frontend** plugin group is off in this project and would help
    > here. Want me to enable it in `.claude/settings.json`? It takes
    > effect next session.

    Then continue with the task as usual. If the user says yes, add the
    group's IDs below to `enabledPlugins` in the project's
    `.claude/settings.json` (create the file if needed; set each ID to
    `true`). Never enable a group without asking. If a group's skills
    already appear in this session, the project has it on; don't mention
    it.

    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: g:
        "- **${name}**: ${g.description}. IDs: ${lib.concatMapStringsSep ", " (p: "`${p}`") g.plugins}"
      ) disabledGroups
    )}
  '';
in
{
  options.claude.plugins = {
    alwaysOn = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Plugin IDs enabled on every host, whatever the groups.";
    };

    groups = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            description = lib.mkOption {
              type = lib.types.str;
              description = "What the group is for; the disabled-plugin-groups rule shows it to Claude.";
            };
            plugins = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              description = "Plugin IDs in the group.";
            };
          };
        }
      );
      description = ''
        Domain plugins grouped by use case.
        Groups not in enabledGroups stay installed but disabled.
      '';
    };

    enabledGroups = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (builtins.attrNames cfg.groups));
      # "engineering" is left out on purpose: its two packs put about a
      # hundred skill descriptions into every session, by far the largest
      # context cost here. It is listed in the disabled-plugin-groups rule
      # like the other groups, so Claude offers it when a task fits.
      default = [ "infra" ];
      example = [
        "engineering"
        "frontend"
        "o11y"
      ];
      description = ''
        Groups of Claude Code plugins to enable globally, on top of the
        always-on ones. Plugins in the other groups are disabled but stay
        installed, so a project can enable them in its .claude/settings.json.
      '';
    };
  };

  config = lib.mkIf config.claude.enable {
    claude.plugins = {
      alwaysOn = [
        "superpowers@superpowers-nix"
        # security-guidance also exists in claude-skills-nix. The official
        # one is the one actually running (confirmed by hook usage counters),
        # so the duplicate stays out to avoid the hook firing twice per call.
        "security-guidance@claude-plugins-official-nix"
        "code-review@claude-plugins-official-nix"
        "code-simplifier@claude-plugins-official-nix"
        "rust-analyzer-lsp@claude-plugins-official-nix"
        "karpathy-coder@claude-skills-nix"
        "zero-hallucination-coder@claude-skills-nix"
        "grill-me@claude-skills-nix"
        "grill-with-docs@claude-skills-nix"
        "handoff-engineering@claude-skills-nix"
        # Always on: the caveman-by-default rule invokes it every session.
        "caveman@claude-skills-nix"
        "interactive-book@krapp-plugins-nix"
      ];

      # claude-skills-nix is a curated subset of alirezarezvani/claude-skills
      # (engineering + personal-productivity skills). Business/executive,
      # marketing, and for-hire-research skills were deliberately dropped; see
      # /doctor's 2026-09-04 cleanup.
      groups = {
        engineering = {
          description = "broad full-stack, backend, security, cloud and DevOps skill packs";
          plugins = [
            "engineering-skills@claude-skills-nix"
            "engineering-advanced-skills@claude-skills-nix"
          ];
        };
        frontend = {
          description = "UI design, accessibility audits, Apple HIG, Playwright tests, demo videos";
          plugins = [
            "frontend-design@claude-plugins-official-nix"
            "a11y-audit@claude-skills-nix"
            "apple-hig-expert@claude-skills-nix"
            "pw@claude-skills-nix"
            "demo-video@claude-skills-nix"
          ];
        };
        infra = {
          description = "Docker, Helm, Kubernetes operators, Terraform, feature flags";
          plugins = [
            "docker-development@claude-skills-nix"
            "helm-chart-builder@claude-skills-nix"
            "kubernetes-operator@claude-skills-nix"
            "terraform-patterns@claude-skills-nix"
            "feature-flags-architect@claude-skills-nix"
          ];
        };
        o11y = {
          description = "observability, SLOs, chaos experiments, performance profiling and benchmarks";
          plugins = [
            "slo-architect@claude-skills-nix"
            "chaos-engineering@claude-skills-nix"
            "codspeed@codspeed"
          ];
        };
        data = {
          description = "Snowflake, data quality audits, statistics, web scraping";
          plugins = [
            "snowflake-development@claude-skills-nix"
            "data-quality-auditor@claude-skills-nix"
            "statistical-analyst@claude-skills-nix"
            "universal-scraping-architect@claude-skills-nix"
          ];
        };
        modernization = {
          description = "understanding and migrating legacy codebases, codebase tours, code-to-PRD";
          plugins = [
            "code-modernization@claude-plugins-official-nix"
            "code-to-prd@claude-skills-nix"
            "code-tour@claude-skills-nix"
          ];
        };
        ai-tooling = {
          description = "building agents, workflows, skills and prompts, LLM cost, tuning Claude Code itself";
          plugins = [
            "agent-harness@claude-skills-nix"
            "agenthub@claude-skills-nix"
            "autoresearch-agent@claude-skills-nix"
            "workflow-builder@claude-skills-nix"
            "prompt-governance@claude-skills-nix"
            "llm-cost-optimizer@claude-skills-nix"
            "self-improving-agent@claude-skills-nix"
            "skillopt-sleep@claude-skills-nix"
            "write-a-skill@claude-skills-nix"
            "fable-goal@claude-skills-nix"
            "claude-coach@claude-skills-nix"
            "collab-proof@claude-skills-nix"
          ];
        };
        research = {
          description = "multi-source research, literature reviews, knowledge wikis, markdown to HTML";
          plugins = [
            "deep-research@claude-skills-nix"
            "research-orchestrator@claude-skills-nix"
            "research-summarizer@claude-skills-nix"
            "llm-wiki@claude-skills-nix"
            "markdown-html-skills@claude-skills-nix"
          ];
        };
        productivity = {
          description = "day planning, weekly review, meetings, email, Google Workspace, Notion, notes";
          plugins = [
            "deep-work@claude-skills-nix"
            "weekly-review@claude-skills-nix"
            "meetings@claude-skills-nix"
            "capture-skill@claude-skills-nix"
            "reflect-skill@claude-skills-nix"
            "email-pair@claude-skills-nix"
            "google-workspace-cli@claude-skills-nix"
            "handoff-productivity@claude-skills-nix"
            "behuman@claude-skills-nix"
            # Bundles Notion Skills + the same Notion MCP server we'd otherwise
            # configure manually; see notion-workspace-plugin's marketplace.json
            # and .mcp.json in the repo.
            "notion-workspace-plugin@notion-marketplace-nix"
          ];
        };
      };
    };

    programs.claude-code = {
      marketplaces = {
        # DO NOT name this key "claude-plugins-official" (or any other name
        # Anthropic reserves for its own marketplaces). Claude Code's `/plugin`
        # command treats those names as reserved and only trusts them when the
        # registered source is a live GitHub reference under the "anthropics"
        # org. Home Manager's programs.claude-code module always registers
        # marketplaces as a local "directory" source pointing at the fetched
        # /nix/store path (see modules/programs/claude-code/lib.nix in the
        # home-manager flake input); it never emits a "github" source, even
        # when the input is `github:anthropics/...`. All GitHub provenance is
        # lost once Nix fetches the flake input to a store path. So a reserved
        # name here always fails with:
        #   "Marketplace ... is registered from an untrusted source: the name
        #    '...' is reserved for official Anthropic marketplaces..."
        # Using a non-reserved key sidesteps the check entirely (the
        # restriction is keyed on the marketplace *name*, not its content).
        claude-plugins-official-nix = inputs.claude-plugins-official;
        # CodSpeed's own marketplace repo (single plugin, source "./"; see
        # its .claude-plugin/marketplace.json). Not a reserved Anthropic
        # name, so no naming workaround needed here.
        codspeed = inputs.codspeed-claude-plugin;
        superpowers-nix = inputs.superpowers;
        claude-skills-nix = inputs.claude-skills;
        # Notion's own marketplace: single plugin, repo root is the
        # plugin (github source, not a plugins/<name> subfolder).
        notion-marketplace-nix = inputs.claude-code-notion-plugin;
        # Cloudflare's own marketplace: single plugin named "cloudflare",
        # repo root is the plugin (source "./" in its marketplace.json).
        # Its plugin is enabled in mcp.nix, with the Cloudflare MCP servers.
        cloudflare-marketplace-nix = inputs.claude-code-cloudflare-plugin;
        # Local marketplace kept in this repo (not a flake input). Not a
        # reserved Anthropic name.
        krapp-plugins-nix = ./claude_marketplace;
      };

      settings.enabledPlugins =
        lib.genAttrs cfg.alwaysOn (_: true)
        // lib.concatMapAttrs (
          group: g: lib.genAttrs g.plugins (_: lib.elem group cfg.enabledGroups)
        ) cfg.groups;

      # Disabled plugins leave no trace in context, so without this rule
      # Claude can't know a disabled group would help with the task.
      # Generated from the groups so it never drifts from what's off.
      rules.disabled-plugin-groups = disabledPluginGroupsRule;
    };
  };
}
