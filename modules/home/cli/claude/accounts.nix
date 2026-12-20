# Two logged-in accounts side by side. claude-personal is plain
# `claude` (~/.claude + ~/.claude.json). claude-work points
# CLAUDE_CONFIG_DIR at claude.workAccount.configDir, whose entries are
# symlinks back into ~/.claude, so settings, plugins, skills, rules, memory
# and history are shared. Only per-account state stays separate:
# the OAuth login, .claude.json, the auth-refreshing daemon, its
# jobs and sessions, caches tied to the plan, and the org's signed
# policy and remote-settings caches.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.claude.workAccount;

  claudePersonal = pkgs.writeShellScriptBin "claude-personal" ''
    unset CLAUDE_CONFIG_DIR
    exec claude "$@"
  '';
  claudeWork = pkgs.writeShellScriptBin "claude-work" ''
    set -eu
    shopt -s dotglob nullglob
    src="$HOME/.claude"
    dst="$HOME/${cfg.configDir}"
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

  # One state file per account.
  stateFiles = [
    "$HOME/.claude.json"
  ]
  ++ lib.optional cfg.enable "$HOME/${cfg.configDir}/.claude.json";
in
{
  options.claude.workAccount = {
    enable =
      lib.mkEnableOption "the claude-work command, a second login that shares everything else with ~/.claude"
      // {
        default = true;
      };

    configDir = lib.mkOption {
      type = lib.types.str;
      default = ".claude-work";
      description = "The work account's CLAUDE_CONFIG_DIR, relative to the home directory.";
    };
  };

  config = lib.mkIf config.claude.enable {
    home.packages = [ claudePersonal ] ++ lib.optional cfg.enable claudeWork;

    # ~/.claude.json holds dynamic state that Claude Code updates at runtime
    # (session data, telemetry, etc.), so it can't be a read-only nix store
    # symlink. We patch it via activation script instead, for every account.
    home.activation.claudeConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      ${lib.optionalString cfg.enable ''mkdir -p "$HOME/${cfg.configDir}"''}
      for CLAUDE_CONFIG in ${lib.concatMapStringsSep " " (f: ''"${f}"'') stateFiles}; do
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
  };
}
