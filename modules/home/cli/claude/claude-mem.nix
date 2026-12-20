# claude-mem: persistent memory across sessions, as a plugin from its own
# marketplace, with its npm dependencies built by Nix.
{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.claude.mem;

  claudeMemNodeModules = import ../../../../pkgs/claude-mem-node-modules.nix {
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

  # claude-mem rewrites ~/.claude-mem/settings.json at runtime, so only
  # pin the keys we care about. Hides the recent-context banner at
  # session start; the model still receives the context. Also picks the
  # login the observer bills to (observerConfigDir); the key is removed
  # when the option is null.
  settingsFilter =
    ''.CLAUDE_MEM_CONTEXT_SHOW_TERMINAL_OUTPUT = "false" | ''
    + (
      if cfg.observerConfigDir == null then
        "del(.CLAUDE_MEM_CLAUDE_CONFIG_DIR)"
      else
        ".CLAUDE_MEM_CLAUDE_CONFIG_DIR = ${builtins.toJSON cfg.observerConfigDir}"
    );
in
{
  options.claude.mem = {
    enable = lib.mkEnableOption "the claude-mem plugin" // {
      default = true;
    };

    observerConfigDir = lib.mkOption {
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
  };

  config = lib.mkIf (config.claude.enable && cfg.enable) {
    programs.claude-code = {
      marketplaces.claude-mem-nix = claudeMemMarketplace;
      settings.enabledPlugins."claude-mem@claude-mem-nix" = true;
    };

    home.activation.claudeMemSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      CLAUDE_MEM_SETTINGS="$HOME/.claude-mem/settings.json"
      mkdir -p "$HOME/.claude-mem"
      [ -f "$CLAUDE_MEM_SETTINGS" ] || echo '{}' > "$CLAUDE_MEM_SETTINGS"
      ${pkgs.jq}/bin/jq ${lib.escapeShellArg settingsFilter} \
        "$CLAUDE_MEM_SETTINGS" > "$CLAUDE_MEM_SETTINGS.tmp" \
        && mv "$CLAUDE_MEM_SETTINGS.tmp" "$CLAUDE_MEM_SETTINGS"
    '';

    # claude-mem's worker starts its Chroma vector store with
    # `uvx chroma-mcp`. Without uvx on PATH, semantic search is off
    # and the worker logs "uvx executable not found" on every write.
    home.packages = [ pkgs.uv ];

    # claude-mem's hooks run a bare `claude-mem`, a launcher its SessionStart
    # hook compiles with bun into ~/.local/bin. The hook refuses any other
    # `claude-mem` earlier on PATH, so the directory has to be on PATH
    # (default.nix adds it) rather than us packaging our own wrapper.
  };
}
