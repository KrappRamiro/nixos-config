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
        aliases = {
          br = "branch --sort=-committerdate";
          co = "checkout";
          df = "diff";
          lg = "log --graph --pretty=format:'%Cred%h%Creset - %C(yellow)%d%Creset %s %C(green)(%cr)%C(bold blue) <%an>%Creset' --abbrev-commit";
          st = "status";
        };
      };
    };
  };
}
