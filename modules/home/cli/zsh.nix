{
  pkgs,
  lib,
  config,
  ...
}: {
  options = {zsh.enable = lib.mkEnableOption "Enables the ZSH shell";};

  config = lib.mkIf config.zsh.enable {
    programs.zsh = {
      enable = true;
      enableCompletion = true;
      history = {
        size = 100000;    # entradas en memoria por sesión
        save = 100000;    # entradas persistidas en ~/.zsh_history
        ignoreAllDups = false; # en caso de true, si el mismo comando ya está en el historial, borra el viejo en vez de duplicar
        share = true;     # todas las sesiones de zsh comparten el mismo historial en tiempo real
      };
      plugins = [
        {
          name = "zsh-history-substring-search";
          src = pkgs.zsh-history-substring-search;
          file = "share/zsh-history-substring-search/zsh-history-substring-search.zsh";
        }
      ];
      initContent = ''
        # Allow # comments in interactive shell. Without this, typing "# foo" at
        # the prompt tries to run "#" as a command → "zsh: command not found: #"
        setopt INTERACTIVE_COMMENTS

        zmodload zsh/terminfo
        bindkey "$terminfo[kcuu1]" history-substring-search-up
        bindkey "$terminfo[kcud1]" history-substring-search-down
        bindkey '^[[A' history-substring-search-up
        bindkey '^[[B' history-substring-search-down
      '';
    };

    # Starship - a customizable prompt for any shell
    programs.starship = {
      enable = true;
      settings = {
        add_newline = false;
        aws.disabled = true;
        gcloud.disabled = true;
        line_break.disabled = true;
      };
    };
  };
}
