# Two logged-in accounts side by side. claude-personal is plain
# `claude` (~/.claude + ~/.claude.json). claude-work points
# CLAUDE_CONFIG_DIR at claude.workAccount.configDir, whose entries are
# symlinks back into ~/.claude, so settings, plugins, skills, rules and
# prompt history are shared. Only per-account state stays separate:
# the OAuth login, .claude.json, the auth-refreshing daemon, its
# jobs and sessions, caches tied to the plan, the org's signed
# policy and remote-settings caches, and projects/ (transcripts and auto
# memory) with .cloud-memory-backups.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.claude.workAccount;
  personal = config.claude.personalAccount;

  claudePersonal = pkgs.writeShellScriptBin "claude-personal" ''
    unset CLAUDE_CONFIG_DIR
    ${lib.optionalString (
      personal.browser != null
    ) "export BROWSER=${lib.escapeShellArg personal.browser}"}
    exec claude "$@"
  '';
  claudeWork = pkgs.writeShellScriptBin "claude-work" ''
    set -eu
    shopt -s dotglob nullglob
    src="$HOME/.claude"
    dst="$HOME/${cfg.configDir}"
    mkdir -p "$dst"
    # Each account keeps its own transcripts and memories, so one account's cloud memory never uploads the other's.
    # .cloud-memory-backups must not be a symlink either: Claude Code 2.1.358 then stops loading memory ("can't tell where this folder's memories are").
    # Older versions of this script linked both, so drop those links.
    for name in projects .cloud-memory-backups; do
      if [ -L "$dst/$name" ]; then
        rm "$dst/$name"
        echo "claude-work: $name is no longer shared with ~/.claude" >&2
      fi
    done
    mkdir -p "$dst/projects"
    # Runs on every launch so entries Claude Code adds to ~/.claude later
    # get shared too.
    for entry in "$src"/*; do
      name="''${entry##*/}"
      case "$name" in
        .credentials.json | .claude.json | .claude.json.* | backups | \
          policy-limits.json* | remote-settings.json* | \
          daemon | daemon.log | sessions | jobs | telemetry | cache | \
          mcp-needs-auth-cache.json | .last-cleanup | \
          projects | .cloud-memory-backups)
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
  options.claude.personalAccount.browser = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "/snap/bin/firefox";
    description = ''
      Browser command that claude-personal opens links with, the login page included.
      It is exported as BROWSER, so commands run inside the session inherit it.
      null uses the system's default browser.
    '';
  };

  options.claude.workAccount = {
    enable =
      lib.mkEnableOption "the claude-work command, a second login that shares settings, plugins, rules and skills with ~/.claude"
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
