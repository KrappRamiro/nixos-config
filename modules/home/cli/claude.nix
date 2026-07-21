{
  lib,
  config,
  pkgs,
  inputs,
  ...
}: {
  options = {
    claude.enable = lib.mkEnableOption "Enables claude";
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

      # mcp-proxy-for-aws needs SigV4 credentials, but ~/.aws/config is a
      # read-only Nix store symlink and the "my-profile" profile
      # defined there has `sso_session = my-sso` set. Botocore treats
      # sso_session as authoritative for a profile: even when
      # ~/.aws/credentials has static aws_access_key_id/secret/session_token
      # for a profile of the same name (e.g. from `assume ... --export`,
      # which only writes to ~/.aws/credentials since that file, unlike
      # config, is writable), the SSO token provider is tried first and
      # fails with "Error loading SSO Token: Token for my-sso does not
      # exist" — the static credentials are never consulted.
      # Environment variables bypass profile resolution entirely, so this
      # wrapper reads the exported static credentials directly out of
      # ~/.aws/credentials and exports them as AWS_ACCESS_KEY_ID /
      # AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN before launching the
      # proxy. Refresh credentials with:
      #   assume my-profile --export
      mcpAwsWrapper = pkgs.writeShellScript "mcp-aws-wrapper" ''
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
    in
    {
      programs.claude-code = {
        enable = true;
        package = pkgs.claude-code;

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
        };

        settings = {
          includeCoAuthoredBy = false;
          enabledPlugins = {
            # The pattern here is "<directory-name>@<marketplace-name>"
            # To know the directory-name, go to the marketplace repo and see the plugins/ folder
            # plugins/rust-analyzer-lsp  <--- this part
            # plugins/frontend-design
            # plugins/gopls-lsp
            "rust-analyzer-lsp@claude-plugins-official-nix" = true;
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
        };
        # skills = {};

        rules = {
          google-dev-style = ./claude_code_rules/google-dev-style.md;
          aws-agent-rules = ./claude_code_rules/aws-agent-rules.md;
        };
      };

      # ~/.claude.json holds dynamic state that Claude Code updates at runtime
      # (session data, telemetry, etc.), so it can't be a read-only nix store
      # symlink. We patch it via activation script instead.
      home.activation.cleanClaudeMarketplaces = lib.hm.dag.entryBefore ["writeBoundary"] ''
        rm -f "$HOME/.claude/plugins/known_marketplaces.json"
      '';

      home.activation.claudeConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
        CLAUDE_CONFIG="$HOME/.claude.json"
        if [ -f "$CLAUDE_CONFIG" ]; then
          ${pkgs.jq}/bin/jq '
            .installMethod = "nix"
            | .autoUpdates = false
            | del(.mcpServers["aws-mcp"])
          ' "$CLAUDE_CONFIG" > "$CLAUDE_CONFIG.tmp" \
            && mv "$CLAUDE_CONFIG.tmp" "$CLAUDE_CONFIG"
        else
          echo '{"installMethod": "nix", "autoUpdates": false}' > "$CLAUDE_CONFIG"
        fi
      '';
    }
  );
}
