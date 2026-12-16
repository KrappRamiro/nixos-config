{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
let
  # Claude Code comes from the nixpkgs-claude input instead of the main
  # nixpkgs, so `just update-claude` can update it alone, often, without a
  # full system update. claude-code is unfree, hence allowUnfree here too.
  claudePkgs = import inputs.nixpkgs-claude {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };

  # Every enabled plugin puts its skill and subagent descriptions into the
  # context of every session, so only general-purpose plugins stay always
  # on. Domain plugins are grouped by use case and turned on per host via
  # `claude.pluginGroups`. A group left out is written as `false`, so a
  # project can still turn one of its plugins on in its own
  # .claude/settings.json, for example:
  #   { "enabledPlugins": { "frontend-design@claude-plugins-official-nix": true } }
  #
  # Plugin IDs follow "<directory-name>@<marketplace-name>". To find the
  # directory name, look at the plugins/ folder of the marketplace repo.
  alwaysOnPlugins = [
    "superpowers@superpowers-nix"
    "claude-mem@claude-mem-nix"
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
    # Always on: the caveman-by-default rule below invokes it every session.
    "caveman@claude-skills-nix"
    "interactive-book@krapp-plugins-nix"
  ];

  # claude-skills-nix is a curated subset of alirezarezvani/claude-skills
  # (engineering + personal-productivity skills). Business/executive,
  # marketing, and for-hire-research skills were deliberately dropped; see
  # /doctor's 2026-09-04 cleanup.
  pluginGroups = {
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
in
{
  options = {
    claude = {
      enable = lib.mkEnableOption "Enables claude";

      cloudflareMcp.enable = lib.mkEnableOption "Cloudflare MCP servers and the cloudflare plugin (which bundles its own MCP server)";

      autoUpdate.enable = lib.mkEnableOption "a daily user timer that runs `just update-claude` in ~/nixos-config";

      adminByRequest.enable = lib.mkEnableOption "the admin-by-request rule and skill, for machines that run the Admin By Request privilege manager (the work laptop)";

      esetAntivirus.enable = lib.mkEnableOption "the eset-antivirus-diagnosis skill, for machines that run ESET Endpoint Antivirus (the work laptop)";

      memObserverConfigDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "~/.claude-work";
        description = ''
          Claude Code config dir whose login the claude-mem observer uses
          (CLAUDE_MEM_CLAUDE_CONFIG_DIR). The worker starts without
          CLAUDE_CONFIG_DIR, so by default it bills the observer to ~/.claude
          (claude-personal), even for claude-work sessions. null leaves the
          default.
        '';
      };

      pluginGroups = lib.mkOption {
        type = lib.types.listOf (lib.types.enum (builtins.attrNames pluginGroups));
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
  };

  config = lib.mkIf config.claude.enable (
    let
      # Concatenate all .md files in redmine_instructions/ alphabetically at eval time.
      # Add new .md files there to extend the instructions without touching this file.
      redmineInstructionsDir = ./redmine_instructions;
      redmineInstructions =
        let
          files = builtins.attrNames (builtins.readDir redmineInstructionsDir);
          mdFiles = builtins.filter (name: lib.hasSuffix ".md" name) files;
          sorted = builtins.sort builtins.lessThan mdFiles;
        in
        lib.concatStringsSep "\n\n" (
          map (name: builtins.readFile (redmineInstructionsDir + "/${name}")) sorted
        );
      # Bake the concatenated content into a Nix store path so it can be
      # volume-mounted into the container (REDMINE_REQUEST_INSTRUCTIONS must be
      # a path inside the container, not a host path or a raw string).
      redmineInstructionsFile = pkgs.writeText "redmine-instructions" redmineInstructions;

      disabledGroups = lib.filterAttrs (
        name: _: !(lib.elem name config.claude.pluginGroups)
      ) pluginGroups;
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
      # Config files read at runtime from ~/.config/redmine/:
      #   url         — Redmine instance URL (e.g. https://redmine.example.com/)
      #   api-key     — Personal API key (My account → API access key in Redmine)
      #   username    — Your Redmine username
      #   user-id     — Your Redmine numeric user ID
      #   rrhh-email — Email address to send the monthly hours report to
      mcpRedmineWrapper = pkgs.writeShellScript "mcp-redmine-wrapper" ''
        # Build a runtime instructions file combining the static Nix store content
        # with user identity read from ~/.config/redmine/ at execution time.
        # {{RRHH_EMAIL}} placeholders in the static file are replaced via sed.
        INSTRUCTIONS_TMP=$(mktemp)
        sed "s|{{RRHH_EMAIL}}|$(cat "$HOME/.config/redmine/rrhh-email")|g" \
          ${redmineInstructionsFile} > "$INSTRUCTIONS_TMP"
        printf '\n## Current user\n\n- Login: `%s`\n- User ID: %s\n' \
          "$(cat "$HOME/.config/redmine/username")" \
          "$(cat "$HOME/.config/redmine/user-id")" \
          >> "$INSTRUCTIONS_TMP"

        docker run -i --rm \
          -e "REDMINE_URL=$(cat "$HOME/.config/redmine/url")" \
          -e "REDMINE_API_KEY=$(cat "$HOME/.config/redmine/api-key")" \
          -v "$INSTRUCTIONS_TMP:/app/INSTRUCTIONS.md:ro" \
          -e REDMINE_REQUEST_INSTRUCTIONS=/app/INSTRUCTIONS.md \
          mcp-redmine
        STATUS=$?
        rm -f "$INSTRUCTIONS_TMP"
        exit $STATUS
      '';

      # Context7 API key is read from ~/.config/context7/api-key at runtime,
      # kept out of the (world-readable) Nix store. Get a key from the
      # dashboard at https://context7.com/dashboard. Falls back to
      # anonymous/rate-limited access if the file isn't present.
      mcpContext7Wrapper = pkgs.writeShellScript "mcp-context7-wrapper" ''
        API_KEY_FILE="$HOME/.config/context7/api-key"
        if [ -f "$API_KEY_FILE" ]; then
          exec ${pkgs.nodejs}/bin/npx -y @upstash/context7-mcp --api-key "$(cat "$API_KEY_FILE")"
        else
          exec ${pkgs.nodejs}/bin/npx -y @upstash/context7-mcp
        fi
      '';

      # Status line shown at the bottom of Claude Code. The script lives next
      # to this file; writeShellApplication puts jq and git on its PATH.
      # Stop hook that, after a turn that committed work, reminds Claude to
      # add what it learned to the repo's "Traps and practices" section
      # (repo-traps rule). The script lives next to this file.
      claudeTrapsHook = pkgs.writeShellApplication {
        name = "claude-code-traps-hook";
        runtimeInputs = [
          pkgs.jq
          pkgs.gnugrep
          pkgs.findutils
          pkgs.coreutils
        ];
        text = builtins.readFile ./claude_code_traps_hook.sh;
      };

      claudeStatusline = pkgs.writeShellApplication {
        name = "claude-code-statusline";
        runtimeInputs = [
          pkgs.jq
          pkgs.git
        ];
        text = builtins.readFile ./claude_code_statusline.sh;
      };

      # mcp-proxy-for-aws signs requests with botocore, which resolves SSO
      # profiles on its own (token from `aws sso login --profile X`).
      # `--profile a b c` makes the first one the default and lets every
      # tool call pick another through its `aws_profile` parameter.
      # Profile names are read from ~/.aws/config at launch so no account
      # names end up in this repo. $AWS_PROFILE, if set, goes first.
      # With no ~/.aws/config, the proxy falls back to the default chain.
      mcpAwsWrapper = pkgs.writeShellScript "mcp-aws-wrapper" ''
        profiles=()
        if [ -n "''${AWS_PROFILE:-}" ]; then
          profiles+=("$AWS_PROFILE")
        fi
        if [ -f "$HOME/.aws/config" ]; then
          while read -r p; do
            [ "$p" = "''${AWS_PROFILE:-}" ] || profiles+=("$p")
          done < <(sed -n 's/^\[profile \(.*\)\]$/\1/p' "$HOME/.aws/config")
        fi
        args=()
        if [ ''${#profiles[@]} -gt 0 ]; then
          args=(--profile "''${profiles[@]}")
        fi
        exec ${pkgs.uv}/bin/uvx mcp-proxy-for-aws@latest \
          https://aws-mcp.us-east-1.api.aws/mcp \
          --metadata INSTALL_SOURCE=aws-cli \
          "''${args[@]}"
      '';

      # Two logged-in accounts side by side. claude-personal is plain
      # `claude` (~/.claude + ~/.claude.json). claude-work points
      # CLAUDE_CONFIG_DIR at ~/.claude-work, whose entries are symlinks
      # back into ~/.claude, so settings, plugins, skills, rules, memory
      # and history are shared. Only per-account state stays separate:
      # the OAuth login, .claude.json, the auth-refreshing daemon, its
      # jobs and sessions, caches tied to the plan, and the org's signed
      # policy and remote-settings caches.
      claudePersonal = pkgs.writeShellScriptBin "claude-personal" ''
        unset CLAUDE_CONFIG_DIR
        exec claude "$@"
      '';
      claudeWork = pkgs.writeShellScriptBin "claude-work" ''
        set -eu
        shopt -s dotglob nullglob
        src="$HOME/.claude"
        dst="$HOME/.claude-work"
        mkdir -p "$dst"
        # Runs on every launch so entries Claude Code adds to ~/.claude later
        # get shared too.
        for entry in "$src"/*; do
          name="''${entry##*/}"
          case "$name" in
            .credentials.json | .claude.json | .claude.json.* | backups | \
              policy-limits.json* | remote-settings.json* | \
              daemon | daemon.log | sessions | jobs | telemetry | cache | \
              mcp-needs-auth-cache.json | .last-cleanup)
              continue
              ;;
          esac
          target="$dst/$name"
          if [ -L "$target" ]; then
            continue
          elif [ -e "$target" ]; then
            echo "claude-work: $target is a real file, not shared with ~/.claude" >&2
          else
            ln -s "$entry" "$target"
          fi
        done
        export CLAUDE_CONFIG_DIR="$dst"
        exec claude "$@"
      '';

      claudeMemNodeModules = import ../../../pkgs/claude-mem-node-modules.nix {
        inherit pkgs lib;
        inherit (inputs) claude-mem;
      };
      # The claude-mem marketplace with node_modules added to the plugin.
      # The downloaded tree-sitter CLI is a generic Linux binary, so it gets
      # patched to run without nix-ld (needed on ubuntu-gocloud too).
      claudeMemMarketplace =
        pkgs.runCommand "claude-mem-marketplace"
          {
            nativeBuildInputs = [ pkgs.autoPatchelfHook ];
            buildInputs = [ pkgs.stdenv.cc.cc.lib ];
          }
          ''
            cp -r ${inputs.claude-mem} $out
            chmod -R u+w $out
            cp -r ${claudeMemNodeModules} $out/plugin/node_modules
            chmod -R u+w $out/plugin/node_modules
            autoPatchelf $out/plugin/node_modules/tree-sitter-cli
          '';
    in
    {
      programs.claude-code = {
        enable = true;
        # Also put ~/.local/bin on claude's own PATH (see home.sessionPath
        # below): hm-session-vars.sh is only sourced once per login, so a
        # session started before that change never picks it up.
        package = pkgs.symlinkJoin {
          name = "claude-code";
          paths = [ claudePkgs.claude-code ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            wrapProgram $out/bin/claude \
              --run 'export PATH="$HOME/.local/bin:$PATH"'
          '';
          inherit (claudePkgs.claude-code) meta version;
        };

        # Claude Code writes to settings.json at runtime (/effort, /model,
        # /config), which turns a store symlink into a real file and breaks
        # the next switch with "would be clobbered". With this, activation
        # merges the declared settings into a writable settings.json and
        # plugins/known_marketplaces.json instead: declared keys win,
        # keys Claude added are kept. Removing a declaration does not remove
        # it from the file.
        mutableSettings = true;

        marketplaces = {
          # DO NOT name this key "claude-plugins-official" (or any other name
          # Anthropic reserves for its own marketplaces). Claude Code's `/plugin`
          # command treats those names as reserved and only trusts them when the
          # registered source is a live GitHub reference under the "anthropics"
          # org. Home Manager's programs.claude-code module always registers
          # marketplaces as a local "directory" source pointing at the fetched
          # /nix/store path (see modules/programs/claude-code/lib.nix in the
          # home-manager flake input) — it never emits a "github" source, even
          # when the input is `github:anthropics/...`. All GitHub provenance is
          # lost once Nix fetches the flake input to a store path. So a reserved
          # name here always fails with:
          #   "Marketplace ... is registered from an untrusted source: the name
          #    '...' is reserved for official Anthropic marketplaces..."
          # Using a non-reserved key sidesteps the check entirely (the
          # restriction is keyed on the marketplace *name*, not its content).
          claude-plugins-official-nix = inputs.claude-plugins-official;
          # CodSpeed's own marketplace repo (single plugin, source "./" — see
          # its .claude-plugin/marketplace.json). Not a reserved Anthropic
          # name, so no naming workaround needed here.
          codspeed = inputs.codspeed-claude-plugin;
          superpowers-nix = inputs.superpowers;
          claude-mem-nix = claudeMemMarketplace;
          claude-skills-nix = inputs.claude-skills;
          # Notion's own marketplace: single plugin, repo root is the
          # plugin (github source, not a plugins/<name> subfolder).
          notion-marketplace-nix = inputs.claude-code-notion-plugin;
          # Cloudflare's own marketplace: single plugin named "cloudflare",
          # repo root is the plugin (source "./" in its marketplace.json).
          cloudflare-marketplace-nix = inputs.claude-code-cloudflare-plugin;
          # Local marketplace kept in this repo (not a flake input). Not a
          # reserved Anthropic name.
          krapp-plugins-nix = ./claude_marketplace;
        };

        settings = {
          includeCoAuthoredBy = false;
          statusLine = {
            type = "command";
            command = "${claudeStatusline}/bin/claude-code-statusline";
          };
          hooks.Stop = [
            {
              hooks = [
                {
                  type = "command";
                  command = "${claudeTrapsHook}/bin/claude-code-traps-hook";
                  timeout = 10;
                }
              ];
            }
          ];
          # Suppresses the "Claude-Session: https://..." trailer Claude Code
          # appends to commits and PR descriptions.
          attribution.sessionUrl = false;
          permissions = {
            defaultMode = "auto";
            # projects/ (transcripts and auto memory) really lives in
            # ~/.local/share/claude-projects; ~/.claude/projects and
            # ~/.claude-work/projects are symlinks to it (see the
            # claudeProjectsDir activation). When a memory write resolves into
            # another account's .claude* dir, Claude Code flags it as a
            # sensitive file and prompts, and no allow rule or added directory
            # overrides that. A resolved path outside .claude* only needs these
            # two. Edit(path) rules cover every file-editing tool, Write
            # included; a Write(path) rule is ignored and flagged in /status.
            allow = [
              "Edit(~/.local/share/claude-projects/**)"
              # The session scratchpad (/tmp/claude-<uid>/...) is throwaway
              # space Claude Code gives each session; deleting in it should
              # never prompt.
              "Bash(rm /tmp/claude-1000/*)"
              "Bash(rm -f /tmp/claude-1000/*)"
              "Bash(rm -rf /tmp/claude-1000/*)"
            ];
            additionalDirectories = [
              "~/.local/share/claude-projects"
            ];
          };
          # Auto mode's classifier flags `rm` on targets it cannot resolve
          # (for example `cd "$DIR"; rm out/*`) and asks. Deleting inside the
          # session scratchpad is always safe.
          autoMode.allow = [
            "$defaults"
            "Deleting files or folders inside Claude's session scratchpad under /tmp/claude-1000/ is allowed, including with rm -rf and globs."
          ];
          # pw-browserstack and pw-testrail are two MCP servers bundled inside
          # the pw plugin's own .mcp.json. Both crash on startup (they ship
          # TypeScript source with no vendored node_modules, so
          # `@modelcontextprotocol/sdk` fails to resolve) and both require
          # paid third-party accounts (BrowserStack, TestRail) that aren't
          # configured anywhere in this repo. Disabling them silences the
          # reconnect errors without disabling the rest of the pw plugin.
          disabledMcpjsonServers = [
            "pw-browserstack"
            "pw-testrail"
          ];
          # Plugin lists live at the top of this file; see alwaysOnPlugins
          # and pluginGroups.
          enabledPlugins =
            lib.genAttrs alwaysOnPlugins (_: true)
            // lib.concatMapAttrs (
              group: g: lib.genAttrs g.plugins (_: lib.elem group config.claude.pluginGroups)
            ) pluginGroups
            // {
              # Bundles Cloudflare's platform-guidance skills (Wrangler,
              # Workers, Durable Objects, Agents SDK, etc.), the
              # /cloudflare:build-agent and /cloudflare:build-mcp slash
              # commands, and its own "cloudflare" MCP server (same endpoint
              # as our manually configured cloudflare-api server below — kept
              # as a harmless duplicate rather than disabled, since it ships
              # inside the plugin's own mcp.json). Gated with the other
              # Cloudflare MCP servers.
              "cloudflare@cloudflare-marketplace-nix" = config.claude.cloudflareMcp.enable;
            };
        };

        mcpServers = {
          nixos = {
            type = "stdio";
            command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
          };
          redmine = {
            type = "stdio";
            command = toString mcpRedmineWrapper;
          };
          aws-mcp = {
            type = "stdio";
            command = toString mcpAwsWrapper;
          };
          # Standalone MCP server (ChromeDevTools/chrome-devtools-mcp), not a
          # Claude Code marketplace plugin — runs via npx like upstream docs.
          # NixOS has no FHS /opt/google/chrome/chrome, and `npx` can't
          # download Playwright/Puppeteer's own Chrome build (dynamic linker
          # expects FHS paths) — point it at the Nix-built chromium instead.
          chrome-devtools = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [
              "-y"
              "chrome-devtools-mcp@latest"
              "--executablePath"
              "${pkgs.chromium}/bin/chromium"
              # No window: a headed browser opened on the active sway
              # workspace and rearranged the user's tiling layout.
              "--headless"
            ];
          };
          # Upstash Context7: up-to-date library/API docs lookup.
          context7 = {
            type = "stdio";
            command = toString mcpContext7Wrapper;
          };
          # Microsoft's official Playwright MCP server: browser automation.
          # Same NixOS caveat as chrome-devtools above — point it at the
          # Nix-built chromium instead of Playwright's own downloaded browser.
          playwright = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [
              "-y"
              "@playwright/mcp@latest"
              "--executable-path"
              "${pkgs.chromium}/bin/chromium"
              # Headless for the same reason as chrome-devtools above.
              # Screenshots and console checks work the same way.
              "--headless"
            ];
          };
          # Notion's official remote MCP server, configured directly here
          # rather than relying on notion-workspace-plugin's bundled
          # .mcp.json below. That plugin's marketplace.json declares its
          # plugin `source` as an explicit GitHub-fetch object
          # ({"source": "github", "repo": "makenotion/..."}) instead of a
          # plain relative-path string like every other multi-plugin
          # marketplace here (e.g. claude-skills-nix uses "./marketing-skill").
          # Home Manager always registers marketplaces as a local
          # "directory" source, discarding GitHub provenance (see the
          # naming-rule comment on `marketplaces` above), so Claude Code
          # can't resolve that GitHub-typed plugin source and its bundled
          # MCP server never registers — confirmed via `claude mcp list`
          # (notion-workspace-plugin doesn't even appear as an attempt,
          # unlike e.g. pw-testrail which uses a relative source and shows
          # up, just failing to connect for unrelated reasons). Streamable
          # HTTP, prompts for OAuth login in-app on first use (see
          # https://developers.notion.com/guides/mcp/get-started-with-mcp).
          notion = {
            type = "http";
            url = "https://mcp.notion.com/mcp";
          };
          # Espressif's hosted docs server: one tool, search_espressif_sources,
          # over datasheets, TRMs and the latest ESP-IDF Programming Guide.
          # Streamable HTTP, one-time GitHub login via /mcp on first use.
          # Rate limited to 40 requests/hour and 200/day.
          espressif-docs = {
            type = "http";
            url = "https://mcp.espressif.com/docs";
          };
          # One Page Love: real one-page sites, sections and typography to
          # study as design references (the new-website skill). Streamable
          # HTTP, free during beta, no key. It returns screenshots and links,
          # never the sites' code or permission to reuse their assets.
          onepagelove = {
            type = "http";
            url = "https://api.onepagelove.com/mcp";
          };
        }
        # Oracle's recommended OCI server (github.com/oracle/mcp): a thin
        # wrapper over the OCI Python SDK, so it can call any OCI API. It
        # reads ~/.oci/config with the profile from oci.profile and its API
        # key. It needs Python 3.13 or newer, so uvx gets
        # the Nix one instead of downloading its own. Only where oci.enable
        # is set (see oci-cli.nix).
        // lib.optionalAttrs config.oci.enable {
          oci = {
            type = "stdio";
            command = "${pkgs.uv}/bin/uvx";
            args = [
              "--python"
              "${pkgs.python313}/bin/python3"
              "oracle.oci-cloud-mcp-server@latest"
            ];
            env = {
              FASTMCP_LOG_LEVEL = "ERROR";
              OCI_CONFIG_PROFILE = config.oci.profile;
              OCI_MCP_AUTH_TYPE = "api_key";
            };
          };
        }
        # Only on desktop/thinkpad (see claude.cloudflareMcp.enable).
        // lib.optionalAttrs config.claude.cloudflareMcp.enable {
          # Cloudflare's official remote MCP servers. All use Streamable
          # HTTP and prompt for OAuth login in-app on first use (see
          # https://developers.cloudflare.com/agents/model-context-protocol/mcp-servers-for-cloudflare/).
          cloudflare-api = {
            type = "http";
            url = "https://mcp.cloudflare.com/mcp";
          };
          cloudflare-docs = {
            type = "http";
            url = "https://docs.mcp.cloudflare.com/mcp";
          };
          cloudflare-workers-bindings = {
            type = "http";
            url = "https://bindings.mcp.cloudflare.com/mcp";
          };
          cloudflare-workers-builds = {
            type = "http";
            url = "https://builds.mcp.cloudflare.com/mcp";
          };
          cloudflare-observability = {
            type = "http";
            url = "https://observability.mcp.cloudflare.com/mcp";
          };
          cloudflare-radar = {
            type = "http";
            url = "https://radar.mcp.cloudflare.com/mcp";
          };
          cloudflare-container = {
            type = "http";
            url = "https://containers.mcp.cloudflare.com/mcp";
          };
          cloudflare-browser = {
            type = "http";
            url = "https://browser.mcp.cloudflare.com/mcp";
          };
          cloudflare-logpush = {
            type = "http";
            url = "https://logs.mcp.cloudflare.com/mcp";
          };
          cloudflare-ai-gateway = {
            type = "http";
            url = "https://ai-gateway.mcp.cloudflare.com/mcp";
          };
          cloudflare-ai-search = {
            type = "http";
            url = "https://autorag.mcp.cloudflare.com/mcp";
          };
          cloudflare-audit-logs = {
            type = "http";
            url = "https://auditlogs.mcp.cloudflare.com/mcp";
          };
          cloudflare-dns-analytics = {
            type = "http";
            url = "https://dns-analytics.mcp.cloudflare.com/mcp";
          };
          cloudflare-dex = {
            type = "http";
            url = "https://dex.mcp.cloudflare.com/mcp";
          };
          cloudflare-casb = {
            type = "http";
            url = "https://casb.mcp.cloudflare.com/mcp";
          };
          cloudflare-graphql = {
            type = "http";
            url = "https://graphql.mcp.cloudflare.com/mcp";
          };
          cloudflare-blog = {
            type = "http";
            url = "https://blog.mcp.cloudflare.com/mcp";
          };
          cloudflare-agents-sdk-docs = {
            type = "http";
            url = "https://agents.cloudflare.com/mcp";
          };
        };
        # Skills only keep their frontmatter description in context until
        # invoked; rules are loaded in full every session. Put situational
        # guidance here, not in rules.
        skills = {
          google-dev-style = ./claude_code_skills/google-dev-style.md;
          runbook-writing-style = ./claude_code_skills/runbook-writing-style.md;
          oracle-cloud = ./claude_code_skills/oracle-cloud.md;
          skill-selection-guide = ./claude_code_skills/skill-selection-guide.md;
          personal-setup = ./claude_code_skills/personal-setup.md;
          new-website = ./claude_code_skills/new-website.md;
        }
        # Global, not a project skill: it must reach sessions in any
        # directory, and survive a reinstall of the work laptop.
        // lib.optionalAttrs config.claude.adminByRequest.enable {
          admin-by-request = ./claude_code_skills/admin-by-request.md;
        }
        # Same reason: ESET quarantines files in any directory, not only here.
        // lib.optionalAttrs config.claude.esetAntivirus.enable {
          eset-antivirus-diagnosis = ./claude_code_skills/eset-antivirus-diagnosis.md;
        };

        rules = {
          aws-agent-rules = ./claude_code_rules/aws-agent-rules.md;
          no-em-dashes = ./claude_code_rules/no-em-dashes.md;
          no-latin-abbreviations = ./claude_code_rules/no-latin-abbreviations.md;
          caveman-by-default = ./claude_code_rules/caveman-by-default.md;
          # One sentence per line in multi-line code comments: easier to read
          # and to diff than comments wrapped at a fixed width.
          comment-line-breaks = ./claude_code_rules/comment-line-breaks.md;
          git-accounts = ./claude_code_rules/git-accounts.md;
          web-verification = ./claude_code_rules/web-verification.md;
          # Turns "go deeper" requests into a sharper task instead of a
          # bigger one: expert view, raw material, methods, external check.
          deeper-not-bigger = ./claude_code_rules/deeper-not-bigger.md;
          # Bash tool traps (hung TUIs, orphaned processes, pkill killing
          # its own shell) learned the hard way; shared by every host.
          shell-hygiene = ./claude_code_rules/shell-hygiene.md;
          # Each repo's CLAUDE.md keeps a "Traps and practices" section that
          # every session grows on its own, so a lesson is learned once.
          repo-traps = ./claude_code_rules/repo-traps.md;
          # The user does not read specs or plans: an agent reviews them
          # against the code, and the user only gets the decisions.
          agent-reviews-specs = ./claude_code_rules/agent-reviews-specs.md;
          # Most context goes to what a session reads, not to the setup: a
          # session once burned 180k tokens dumping whole files.
          context-economy = ./claude_code_rules/context-economy.md;
          # Tests, builds, searches and mechanical edits go to Haiku: cheaper,
          # and their output stays out of the main context.
          haiku-delegation = ./claude_code_rules/haiku-delegation.md;
          # Short on purpose: points every session at nixos-config and
          # krappvim; the detail lives in the personal-setup skill.
          personal-setup = ./claude_code_rules/personal-setup.md;
          # Disabled plugins leave no trace in context, so without this rule
          # Claude can't know a disabled group would help with the task.
          # Generated from pluginGroups so it never drifts from what's off.
          disabled-plugin-groups = disabledPluginGroupsRule;
        }
        # Short pointer that makes every session load the admin-by-request
        # skill before touching sudo, nsswitch, PAM or ABR itself: a skill
        # description alone was not enough to stop a session from stopping
        # abr-service, which broke sudo.
        // lib.optionalAttrs config.claude.adminByRequest.enable {
          admin-by-request = ./claude_code_rules/admin-by-request.md;
        };
      };

      home = {
        # Overwrite the generated plugin dir instead of moving it aside as
        # claude-code-home-manager.backup (home-manager.backupFileExtension on
        # the NixOS hosts). Claude Code loads every dir under skills/ as a
        # plugin, so a stale .backup keeps serving old MCP servers.
        file."${config.programs.claude-code.configDir}/skills/claude-code-home-manager".force = true;

        activation = {
          # ~/.claude.json holds dynamic state that Claude Code updates at runtime
          # (session data, telemetry, etc.), so it can't be a read-only nix store
          # symlink. We patch it via activation script instead.
          cleanClaudeMarketplaces = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
            # Only the old store symlink: with mutableSettings the file is
            # writable and merged after linkGeneration, so keep it.
            if [ -L "$HOME/.claude/plugins/known_marketplaces.json" ]; then
              rm -f "$HOME/.claude/plugins/known_marketplaces.json"
            fi
          '';

          # Patches both accounts' state files: ~/.claude.json (claude-personal)
          # and ~/.claude-work/.claude.json (claude-work).
          claudeConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            mkdir -p "$HOME/.claude-work"
            for CLAUDE_CONFIG in "$HOME/.claude.json" "$HOME/.claude-work/.claude.json"; do
              if [ -f "$CLAUDE_CONFIG" ]; then
                ${pkgs.jq}/bin/jq '
                  .installMethod = "nix"
                  | .autoUpdates = false
                  | .copyOnSelect = false
                  | del(.mcpServers["aws-mcp"])
                ' "$CLAUDE_CONFIG" > "$CLAUDE_CONFIG.tmp" \
                  && mv "$CLAUDE_CONFIG.tmp" "$CLAUDE_CONFIG"
              else
                echo '{"installMethod": "nix", "autoUpdates": false, "copyOnSelect": false}' > "$CLAUDE_CONFIG"
              fi
            done
          '';

          # Moves projects/ out of ~/.claude once and leaves a symlink behind
          # (why: see permissions.additionalDirectories). Same filesystem, so
          # the mv is a rename and running sessions keep their open files.
          claudeProjectsDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            real="$HOME/.local/share/claude-projects"
            link="$HOME/.claude/projects"
            if [ -d "$link" ] && [ ! -L "$link" ]; then
              if [ -e "$real" ]; then
                echo "claude: $real already exists, not moving $link" >&2
              else
                run mkdir -p "$(dirname "$real")"
                run mv "$link" "$real"
                run ln -s "$real" "$link"
              fi
            elif [ ! -e "$link" ]; then
              run mkdir -p "$real" "$HOME/.claude"
              run ln -s "$real" "$link"
            fi
          '';

          # claude-mem rewrites ~/.claude-mem/settings.json at runtime, so only
          # pin the keys we care about. Hides the recent-context banner at
          # session start; the model still receives the context. Also picks the
          # login the observer bills to (claude.memObserverConfigDir); the
          # key is removed when the option is null.
          claudeMemSettings =
            let
              observerDir = config.claude.memObserverConfigDir;
              filter =
                ''.CLAUDE_MEM_CONTEXT_SHOW_TERMINAL_OUTPUT = "false" | ''
                + (
                  if observerDir == null then
                    "del(.CLAUDE_MEM_CLAUDE_CONFIG_DIR)"
                  else
                    ".CLAUDE_MEM_CLAUDE_CONFIG_DIR = ${builtins.toJSON observerDir}"
                );
            in
            lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              CLAUDE_MEM_SETTINGS="$HOME/.claude-mem/settings.json"
              mkdir -p "$HOME/.claude-mem"
              [ -f "$CLAUDE_MEM_SETTINGS" ] || echo '{}' > "$CLAUDE_MEM_SETTINGS"
              ${pkgs.jq}/bin/jq ${lib.escapeShellArg filter} \
                "$CLAUDE_MEM_SETTINGS" > "$CLAUDE_MEM_SETTINGS.tmp" \
                && mv "$CLAUDE_MEM_SETTINGS.tmp" "$CLAUDE_MEM_SETTINGS"
            '';
        };

        packages = [
          claudePersonal
          claudeWork
          # claude-mem's worker starts its Chroma vector store with
          # `uvx chroma-mcp`. Without uvx on PATH, semantic search is off
          # and the worker logs "uvx executable not found" on every write.
          pkgs.uv
          # The Read tool renders PDF pages with pdftoppm.
          # Without it, reading a PDF fails with "pdftoppm is not installed".
          pkgs.poppler-utils
        ];

        # claude-mem's hooks run a bare `claude-mem`, a launcher its SessionStart
        # hook compiles with bun into ~/.local/bin. The hook refuses any other
        # `claude-mem` earlier on PATH, so the directory has to be on PATH
        # rather than us packaging our own wrapper.
        sessionPath = [ "$HOME/.local/bin" ];

      };

      # Daily `just update-claude`: bumps the nixpkgs-claude input and
      # applies it (deploy on NixOS, home-switch elsewhere). It leaves
      # flake.lock modified for you to commit. It skips the run when the
      # repo has other uncommitted changes, so it never applies half-done
      # work. Logs: journalctl --user -u claude-update.
      systemd.user = lib.mkIf config.claude.autoUpdate.enable {
        services.claude-update = {
          Unit = {
            Description = "Update Claude Code from the nixpkgs-claude input";
            After = [ "network-online.target" ];
          };
          Service = {
            Type = "oneshot";
            ExecStart = toString (
              pkgs.writeShellScript "claude-update" ''
                set -euo pipefail
                # systemd user units get a minimal PATH. These cover nix,
                # just and git on both kinds of host, sudo's setuid wrapper
                # and nixos-rebuild at the path the sudo rule allows.
                export PATH="/run/wrappers/bin:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/bin:/bin"
                cd "${config.home.homeDirectory}/nixos-config"
                if [ -n "$(git status --porcelain -- . ':!flake.lock')" ]; then
                  echo "nixos-config has uncommitted changes besides flake.lock, skipping"
                  exit 0
                fi
                just update-claude
              ''
            );
          };
        };
        timers.claude-update = {
          Unit.Description = "Daily Claude Code update";
          Timer = {
            OnCalendar = "daily";
            # Run at the next boot if the machine was off at the scheduled time.
            Persistent = true;
            RandomizedDelaySec = "1h";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };

    }
  );
}
