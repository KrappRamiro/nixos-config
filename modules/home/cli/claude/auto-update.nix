# Daily `just update-claude`: bumps the claude-code-nix input and
# applies it (deploy on NixOS, home-switch elsewhere). It leaves
# flake.lock modified for you to commit. It skips the run when the
# repo has other uncommitted changes, so it never applies half-done
# work. Logs: journalctl --user -u claude-update.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.claude.autoUpdate;
in
{
  options.claude.autoUpdate = {
    enable = lib.mkEnableOption "a daily user timer that runs `just update-claude` in claude.autoUpdate.repoDir";

    repoDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/nixos-config";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/nixos-config"'';
      description = "Checkout of this repository the timer updates.";
    };

    onCalendar = lib.mkOption {
      type = lib.types.str;
      default = "daily";
      description = "When the timer fires (systemd OnCalendar syntax).";
    };
  };

  config = lib.mkIf (config.claude.enable && cfg.enable) {
    systemd.user = {
      services.claude-update = {
        Unit = {
          Description = "Update Claude Code from the claude-code-nix input";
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
              cd "${cfg.repoDir}"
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
          OnCalendar = cfg.onCalendar;
          # Run at the next boot if the machine was off at the scheduled time.
          Persistent = true;
          RandomizedDelaySec = "1h";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
