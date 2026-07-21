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
    in
    {
      programs.claude-code = {
        enable = true;
        package = pkgs.claude-code;

        marketplaces = {
          claude-plugins-official = inputs.claude-plugins-official;
        };

        settings = {
          includeCoAuthoredBy = false;
          enabledPlugins = {
            # The pattern here is "<directory-name>@<marketplace-name>"
            # To know the directory-name, go to the marketplace repo and see the plugins/ folder
            # plugins/rust-analyzer-lsp  <--- this part
            # plugins/frontend-design
            # plugins/gopls-lsp
            "rust-analyzer-lsp@claude-plugins-official" = true;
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
          ${pkgs.jq}/bin/jq '.installMethod = "nix" | .autoUpdates = false' "$CLAUDE_CONFIG" > "$CLAUDE_CONFIG.tmp" \
            && mv "$CLAUDE_CONFIG.tmp" "$CLAUDE_CONFIG"
        else
          echo '{"installMethod": "nix", "autoUpdates": false}' > "$CLAUDE_CONFIG"
        fi
      '';
    }
  );
}
