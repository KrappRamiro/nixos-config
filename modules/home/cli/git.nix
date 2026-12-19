{
  lib,
  config,
  ...
}:
{
  options = {
    git.enable = lib.mkEnableOption "Enables git";
    git.email = lib.mkOption {
      type = lib.types.str;
      default = "contact@krapp.dev";
      description = "Git user email address";
    };
  };

  config = lib.mkIf config.git.enable {
    programs.git = {
      enable = true;
      settings = {
        user.name = "Ramiro Krapp";
        user.email = config.git.email;
        push.default = "simple"; # Match modern push behavior
        credential.helper = "cache --timeout=7200";
        init.defaultBranch = "main"; # Set default new branches to 'main'
        log.decorate = "full"; # Show branch/tag info in git log
        log.date = "iso"; # ISO 8601 date format
        # Conflict resolution style for readable diffs
        merge.conflictStyle = "diff3";
        push.autoSetupRemote = "true";
        pull.rebase = true; # Reconcile divergent branches by rebasing, no prompt
        rebase.autoStash = true; # Allow pull with a dirty tree
        alias = {
          br = "branch --sort=-committerdate";
          co = "checkout";
          df = "diff";
          lg = "log --graph --pretty=format:'%Cred%h%Creset - %C(yellow)%d%Creset %s %C(green)(%cr)%C(bold blue) <%an>%Creset' --abbrev-commit";
          st = "status";
        };
      };
      includes = [
        # Machine-local config, kept out of this repo on purpose: work
        # identity, client-specific URL rewrites, and anything else that
        # must never land in git history. Git ignores the include if the
        # file doesn't exist, so personal machines need nothing here.
        { path = "~/.config/git/local.config"; }
        # Personal repos always commit with the personal email, even on a
        # work machine where local.config sets the work one. Listed after
        # local.config so it wins.
        {
          condition = "hasconfig:remote.*.url:git@github.com:KrappRamiro/**";
          contents.user.email = "contact@krapp.dev";
        }
        {
          condition = "hasconfig:remote.*.url:https://github.com/KrappRamiro/**";
          contents.user.email = "contact@krapp.dev";
        }
        # The club-vanta GitHub organization is also the user's own.
        {
          condition = "hasconfig:remote.*.url:git@github.com:club-vanta/**";
          contents.user.email = "contact@krapp.dev";
        }
        {
          condition = "hasconfig:remote.*.url:https://github.com/club-vanta/**";
          contents.user.email = "contact@krapp.dev";
        }
      ];
    };
  };
}
