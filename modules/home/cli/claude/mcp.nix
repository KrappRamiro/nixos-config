# MCP servers. Each one has its own enable option under claude.mcp, so a host
# can drop the ones it has no use for. The defaults keep the general-purpose
# servers on everywhere; Cloudflare and OCI are opt-in.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.claude.mcp;

  mkServerOption =
    description:
    lib.mkEnableOption description
    // {
      default = true;
    };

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

  # Config files read at runtime from claude.mcp.redmine.configDir:
  #   url         Redmine instance URL (for example https://redmine.example.com/)
  #   api-key     Personal API key (My account, API access key in Redmine)
  #   username    Your Redmine username
  #   user-id     Your Redmine numeric user ID
  #   rrhh-email  Email address to send the monthly hours report to
  redmineDir = cfg.redmine.configDir;
  mcpRedmineWrapper = pkgs.writeShellScript "mcp-redmine-wrapper" ''
    # Build a runtime instructions file combining the static Nix store content
    # with user identity read from ~/.config/redmine/ at execution time.
    # {{RRHH_EMAIL}} placeholders in the static file are replaced via sed.
    INSTRUCTIONS_TMP=$(mktemp)
    sed "s|{{RRHH_EMAIL}}|$(cat "${redmineDir}/rrhh-email")|g" \
      ${redmineInstructionsFile} > "$INSTRUCTIONS_TMP"
    printf '\n## Current user\n\n- Login: `%s`\n- User ID: %s\n' \
      "$(cat "${redmineDir}/username")" \
      "$(cat "${redmineDir}/user-id")" \
      >> "$INSTRUCTIONS_TMP"

    docker run -i --rm \
      -e "REDMINE_URL=$(cat "${redmineDir}/url")" \
      -e "REDMINE_API_KEY=$(cat "${redmineDir}/api-key")" \
      -v "$INSTRUCTIONS_TMP:/app/INSTRUCTIONS.md:ro" \
      -e REDMINE_REQUEST_INSTRUCTIONS=/app/INSTRUCTIONS.md \
      ${cfg.redmine.image}
    STATUS=$?
    rm -f "$INSTRUCTIONS_TMP"
    exit $STATUS
  '';

  # The Context7 API key is read at runtime from claude.mcp.context7.apiKeyFile,
  # kept out of the (world-readable) Nix store. Get a key from the
  # dashboard at https://context7.com/dashboard. Falls back to
  # anonymous/rate-limited access if the file isn't present.
  mcpContext7Wrapper = pkgs.writeShellScript "mcp-context7-wrapper" ''
    API_KEY_FILE="${cfg.context7.apiKeyFile}"
    if [ -f "$API_KEY_FILE" ]; then
      exec ${pkgs.nodejs}/bin/npx -y @upstash/context7-mcp --api-key "$(cat "$API_KEY_FILE")"
    else
      exec ${pkgs.nodejs}/bin/npx -y @upstash/context7-mcp
    fi
  '';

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
      ${cfg.aws.url} \
      --metadata INSTALL_SOURCE=aws-cli \
      "''${args[@]}"
  '';

  browser = "${cfg.browser.package}/bin/${cfg.browser.binary}";
  headlessArg = flag: lib.optional cfg.browser.headless flag;

  # Cloudflare's official remote MCP servers, by name and host.
  # All use Streamable HTTP and prompt for OAuth login in-app on first use (see
  # https://developers.cloudflare.com/agents/model-context-protocol/mcp-servers-for-cloudflare/).
  cloudflareServers = {
    cloudflare-api = "mcp.cloudflare.com";
    cloudflare-docs = "docs.mcp.cloudflare.com";
    cloudflare-workers-bindings = "bindings.mcp.cloudflare.com";
    cloudflare-workers-builds = "builds.mcp.cloudflare.com";
    cloudflare-observability = "observability.mcp.cloudflare.com";
    cloudflare-radar = "radar.mcp.cloudflare.com";
    cloudflare-container = "containers.mcp.cloudflare.com";
    cloudflare-browser = "browser.mcp.cloudflare.com";
    cloudflare-logpush = "logs.mcp.cloudflare.com";
    cloudflare-ai-gateway = "ai-gateway.mcp.cloudflare.com";
    cloudflare-ai-search = "autorag.mcp.cloudflare.com";
    cloudflare-audit-logs = "auditlogs.mcp.cloudflare.com";
    cloudflare-dns-analytics = "dns-analytics.mcp.cloudflare.com";
    cloudflare-dex = "dex.mcp.cloudflare.com";
    cloudflare-casb = "casb.mcp.cloudflare.com";
    cloudflare-graphql = "graphql.mcp.cloudflare.com";
    cloudflare-blog = "blog.mcp.cloudflare.com";
    cloudflare-agents-sdk-docs = "agents.cloudflare.com";
  };
in
{
  options.claude.mcp = {
    nixos.enable = mkServerOption "the mcp-nixos server (nixpkgs, NixOS and Home Manager options)";

    context7 = {
      enable = mkServerOption "the Context7 server (current library docs)";
      apiKeyFile = lib.mkOption {
        type = lib.types.str;
        default = "$HOME/.config/context7/api-key";
        description = "File with the Context7 API key, read at launch (shell variables expand). Missing file means anonymous access.";
      };
    };

    browser = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.chromium;
        defaultText = lib.literalExpression "pkgs.chromium";
        description = ''
          Browser the playwright and chrome-devtools servers drive.
          NixOS has no FHS /opt/google/chrome/chrome, and `npx` can't run
          Playwright's or Puppeteer's own downloaded Chrome build (its
          dynamic linker expects FHS paths), so they get a Nix-built one.
        '';
      };
      binary = lib.mkOption {
        type = lib.types.str;
        default = "chromium";
        description = "Executable name inside browser.package's bin/.";
      };
      headless = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run the browser without a window. A headed browser opened on the active sway workspace and rearranged the tiling layout.";
      };
    };
    playwright.enable = mkServerOption "Microsoft's Playwright server (browser automation)";
    chromeDevtools.enable = mkServerOption "the chrome-devtools server";

    redmine = {
      enable = mkServerOption "the Redmine server (runs the mcp-redmine Docker image)";
      configDir = lib.mkOption {
        type = lib.types.str;
        default = "$HOME/.config/redmine";
        description = "Folder with the url, api-key, username, user-id and rrhh-email files, read at launch.";
      };
      image = lib.mkOption {
        type = lib.types.str;
        default = "mcp-redmine";
        description = "Docker image that runs the server.";
      };
    };

    aws = {
      enable = mkServerOption "the AWS MCP server, through mcp-proxy-for-aws";
      url = lib.mkOption {
        type = lib.types.str;
        default = "https://aws-mcp.us-east-1.api.aws/mcp";
        description = "AWS MCP endpoint the proxy signs requests for.";
      };
    };

    notion.enable = mkServerOption "Notion's remote server";
    espressif.enable = mkServerOption "Espressif's docs server";
    onepagelove.enable = mkServerOption "the One Page Love server (design references for the new-website skill)";

    cloudflare.enable = lib.mkEnableOption "Cloudflare MCP servers and the cloudflare plugin (which bundles its own MCP server)";

    oci.enable = lib.mkOption {
      type = lib.types.bool;
      default = config.oci.enable;
      defaultText = lib.literalExpression "config.oci.enable";
      description = "Oracle's OCI server. It reads ~/.oci/config with the profile from oci.profile.";
    };
  };

  config = lib.mkIf config.claude.enable {
    programs.claude-code = {
      mcpServers =
        lib.optionalAttrs cfg.nixos.enable {
          nixos = {
            type = "stdio";
            command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
          };
        }
        // lib.optionalAttrs cfg.redmine.enable {
          redmine = {
            type = "stdio";
            command = toString mcpRedmineWrapper;
          };
        }
        // lib.optionalAttrs cfg.aws.enable {
          aws-mcp = {
            type = "stdio";
            command = toString mcpAwsWrapper;
          };
        }
        # Standalone server (ChromeDevTools/chrome-devtools-mcp), not a
        # Claude Code marketplace plugin; runs via npx like upstream docs.
        // lib.optionalAttrs cfg.chromeDevtools.enable {
          chrome-devtools = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [
              "-y"
              "chrome-devtools-mcp@latest"
              "--executablePath"
              browser
            ]
            ++ headlessArg "--headless";
          };
        }
        // lib.optionalAttrs cfg.context7.enable {
          # Upstash Context7: up-to-date library/API docs lookup.
          context7 = {
            type = "stdio";
            command = toString mcpContext7Wrapper;
          };
        }
        // lib.optionalAttrs cfg.playwright.enable {
          playwright = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [
              "-y"
              "@playwright/mcp@latest"
              "--executable-path"
              browser
            ]
            ++ headlessArg "--headless";
          };
        }
        # Notion's official remote MCP server, configured directly here
        # rather than relying on notion-workspace-plugin's bundled
        # .mcp.json. That plugin's marketplace.json declares its
        # plugin `source` as an explicit GitHub-fetch object
        # ({"source": "github", "repo": "makenotion/..."}) instead of a
        # plain relative-path string like every other multi-plugin
        # marketplace here (for example claude-skills-nix uses "./marketing-skill").
        # Home Manager always registers marketplaces as a local
        # "directory" source, discarding GitHub provenance (see the
        # naming-rule comment on `marketplaces` in plugins.nix), so Claude Code
        # can't resolve that GitHub-typed plugin source and its bundled
        # MCP server never registers (confirmed with `claude mcp list`).
        # Streamable HTTP, prompts for OAuth login in-app on first use (see
        # https://developers.notion.com/guides/mcp/get-started-with-mcp).
        // lib.optionalAttrs cfg.notion.enable {
          notion = {
            type = "http";
            url = "https://mcp.notion.com/mcp";
          };
        }
        # Espressif's hosted docs server: one tool, search_espressif_sources,
        # over datasheets, TRMs and the latest ESP-IDF Programming Guide.
        # Streamable HTTP, one-time GitHub login via /mcp on first use.
        # Rate limited to 40 requests/hour and 200/day.
        // lib.optionalAttrs cfg.espressif.enable {
          espressif-docs = {
            type = "http";
            url = "https://mcp.espressif.com/docs";
          };
        }
        # One Page Love: real one-page sites, sections and typography to
        # study as design references (the new-website skill). Streamable
        # HTTP, free during beta, no key. It returns screenshots and links,
        # never the sites' code or permission to reuse their assets.
        // lib.optionalAttrs cfg.onepagelove.enable {
          onepagelove = {
            type = "http";
            url = "https://api.onepagelove.com/mcp";
          };
        }
        # Oracle's recommended OCI server (github.com/oracle/mcp): a thin
        # wrapper over the OCI Python SDK, so it can call any OCI API. It
        # reads ~/.oci/config with the profile from oci.profile and its API
        # key. It needs Python 3.13 or newer, so uvx gets
        # the Nix one instead of downloading its own.
        // lib.optionalAttrs cfg.oci.enable {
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
        // lib.optionalAttrs cfg.cloudflare.enable (
          lib.mapAttrs (_: host: {
            type = "http";
            url = "https://${host}/mcp";
          }) cloudflareServers
        );

      # pw-browserstack and pw-testrail are two MCP servers bundled inside
      # the pw plugin's own .mcp.json. Both crash on startup (they ship
      # TypeScript source with no vendored node_modules, so
      # `@modelcontextprotocol/sdk` fails to resolve) and both require
      # paid third-party accounts (BrowserStack, TestRail) that aren't
      # configured anywhere in this repo. Disabling them silences the
      # reconnect errors without disabling the rest of the pw plugin.
      settings.disabledMcpjsonServers = [
        "pw-browserstack"
        "pw-testrail"
      ];

      # Bundles Cloudflare's platform-guidance skills (Wrangler,
      # Workers, Durable Objects, Agents SDK, etc.), the
      # /cloudflare:build-agent and /cloudflare:build-mcp slash
      # commands, and its own "cloudflare" MCP server (same endpoint
      # as the cloudflare-api server above, kept as a harmless duplicate
      # rather than disabled, since it ships inside the plugin's own
      # mcp.json). Gated with the other Cloudflare MCP servers.
      settings.enabledPlugins."cloudflare@cloudflare-marketplace-nix" = cfg.cloudflare.enable;
    };
  };
}
