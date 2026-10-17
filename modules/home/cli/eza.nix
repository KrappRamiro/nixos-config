{
  lib,
  config,
  ...
}:
{
  options = {
    eza.enable = lib.mkEnableOption "Enables eza, a modern replacement for ls";
  };

  config = lib.mkIf config.eza.enable {
    programs.eza = {
      enable = true;
      enableZshIntegration = true;
    };

    programs.zsh.shellAliases = {
      # Size tree: directories sorted by size, largest first
      stree = "eza -lDT -rs size --total-size --no-permissions --no-user --no-time --no-quotes";
      # Tree with git status, timestamps, directories first
      tree = "eza -lgT --git --group-directories-first --time-style=long-iso --no-quotes";
    };
  };
}
