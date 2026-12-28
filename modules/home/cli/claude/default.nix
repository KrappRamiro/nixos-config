# Claude Code, configured through Home Manager's programs.claude-code.
# This file holds the package and the settings every host shares.
# The rest is split by concern, each part with its own options under `claude.*`:
#   plugins.nix       marketplaces, always-on plugins and plugin groups
#   mcp.nix           MCP servers, each one toggleable
#   instructions.nix  global rules and skills
#   accounts.nix      claude-personal and claude-work, and their state files
#   claude-mem.nix    the claude-mem plugin and its settings
#   auto-update.nix   the daily `just update-claude` timer
{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.claude;

  # Claude Code comes from the claude-code-nix input instead of nixpkgs, so `just update-claude` can update it alone, often, without a full system update.
  # That flake follows Anthropic's releases within hours; nixpkgs waits on Hydra.
  claudeCode = inputs.claude-code-nix.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;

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

  # Status line shown at the bottom of Claude Code. The script lives next
  # to this file; writeShellApplication puts jq and git on its PATH.
  claudeStatusline = pkgs.writeShellApplication {
    name = "claude-code-statusline";
    runtimeInputs = [
      pkgs.jq
      pkgs.git
    ];
    text = builtins.readFile ./claude_code_statusline.sh;
  };
in
{
  imports = [
    ./plugins.nix
    ./mcp.nix
    ./instructions.nix
    ./accounts.nix
    ./claude-mem.nix
    ./auto-update.nix
  ];

  options.claude = {
    enable = lib.mkEnableOption "Enables claude";

    projectsDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = ".local/share/claude-projects";
      description = ''
        Where Claude Code's projects/ folder (transcripts and auto memory)
        really lives, relative to the home directory.
        ~/.claude/projects becomes a symlink to it.
        null keeps it as a real folder in ~/.claude, which cloud memory needs:
        Claude Code does not move memories to the account from behind a symlink.
        null requires claude.workAccount.enable = false.
      '';
    };

    scratchpadDir = lib.mkOption {
      type = lib.types.str;
      default = "/tmp/claude-1000";
      description = ''
        Parent of the session scratchpads Claude Code creates, /tmp/claude-<uid>.
        Deleting inside it is allowed without a prompt.
      '';
    };

    defaultMode = lib.mkOption {
      type = lib.types.str;
      default = "auto";
      example = "acceptEdits";
      description = "Claude Code's permissions.defaultMode.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.projectsDir != null || !cfg.workAccount.enable;
        message = "claude.projectsDir = null needs claude.workAccount.enable = false: claude-work prompts on every memory write when projects/ lives in ~/.claude.";
      }
    ];

    programs.claude-code = {
      enable = true;
      # Also put ~/.local/bin on claude's own PATH (see home.sessionPath
      # below): hm-session-vars.sh is only sourced once per login, so a
      # session started before that change never picks it up.
      package = pkgs.symlinkJoin {
        name = "claude-code";
        paths = [ claudeCode ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/claude \
            --run 'export PATH="$HOME/.local/bin:$PATH"'
        '';
        inherit (claudeCode) meta version;
      };

      # Claude Code writes to settings.json at runtime (/effort, /model,
      # /config), which turns a store symlink into a real file and breaks
      # the next switch with "would be clobbered". With this, activation
      # merges the declared settings into a writable settings.json and
      # plugins/known_marketplaces.json instead: declared keys win,
      # keys Claude added are kept. Removing a declaration does not remove
      # it from the file.
      mutableSettings = true;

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
          inherit (cfg) defaultMode;
          # Unless claude.projectsDir is null, projects/ (transcripts and
          # auto memory) really lives there; ~/.claude/projects and the work account's
          # projects/ are symlinks to it (see the claudeProjectsDir
          # activation). When a memory write resolves into another
          # account's .claude* dir, Claude Code flags it as a sensitive
          # file and prompts, and no allow rule or added directory
          # overrides that. A resolved path outside .claude* only needs
          # these two. Edit(path) rules cover every file-editing tool,
          # Write included; a Write(path) rule is ignored and flagged in
          # /status.
          allow = lib.optional (cfg.projectsDir != null) "Edit(~/${cfg.projectsDir}/**)" ++ [
            # The session scratchpad is throwaway space Claude Code gives
            # each session; deleting in it should never prompt.
            "Bash(rm ${cfg.scratchpadDir}/*)"
            "Bash(rm -f ${cfg.scratchpadDir}/*)"
            "Bash(rm -rf ${cfg.scratchpadDir}/*)"
          ];
          additionalDirectories = lib.optional (cfg.projectsDir != null) "~/${cfg.projectsDir}";
        };
        # Auto mode's classifier flags `rm` on targets it cannot resolve
        # (for example `cd "$DIR"; rm out/*`) and asks. Deleting inside the
        # session scratchpad is always safe.
        autoMode.allow = [
          "$defaults"
          "Deleting files or folders inside Claude's session scratchpad under ${cfg.scratchpadDir}/ is allowed, including with rm -rf and globs."
        ];
      };
    };

    home = {
      # Overwrite the generated plugin dir instead of moving it aside as
      # claude-code-home-manager.backup (home-manager.backupFileExtension on
      # the NixOS hosts). Claude Code loads every dir under skills/ as a
      # plugin, so a stale .backup keeps serving old MCP servers.
      file."${config.programs.claude-code.configDir}/skills/claude-code-home-manager".force = true;

      activation = {
        cleanClaudeMarketplaces = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
          # Only the old store symlink: with mutableSettings the file is
          # writable and merged after linkGeneration, so keep it.
          if [ -L "$HOME/.claude/plugins/known_marketplaces.json" ]; then
            rm -f "$HOME/.claude/plugins/known_marketplaces.json"
          fi
        '';

        # With projectsDir set, moves projects/ out of ~/.claude once and leaves a symlink behind (why: see permissions.allow).
        # With null, undoes that: the real folder goes back to ~/.claude/projects.
        # Same filesystem, so the mv is a rename and running sessions keep their open files.
        claudeProjectsDir = lib.hm.dag.entryAfter [ "writeBoundary" ] (
          if cfg.projectsDir == null then
            ''
              link="$HOME/.claude/projects"
              if [ -L "$link" ]; then
                real="$(readlink -f "$link" || true)"
                if [ -d "$real" ]; then
                  # Swap in one step: a failure can never leave projects/ missing, which Claude Code would silently replace with an empty one.
                  run mv --exchange -T "$real" "$link"
                  run rm "$real"
                else
                  echo "claude: $link points to a missing folder, leaving it alone" >&2
                fi
              fi
            ''
          else
            ''
              real="$HOME/${cfg.projectsDir}"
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
            ''
        );
      };

      # The Read tool renders PDF pages with pdftoppm.
      # Without it, reading a PDF fails with "pdftoppm is not installed".
      packages = [ pkgs.poppler-utils ];

      # claude-mem's hooks and the claude wrapper above look in ~/.local/bin.
      sessionPath = [ "$HOME/.local/bin" ];
    };
  };
}
