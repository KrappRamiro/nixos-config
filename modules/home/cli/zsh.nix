{
  pkgs,
  lib,
  config,
  ...
}:
let
  starshipSettings = {
    add_newline = false;
    aws.disabled = true;
    gcloud.disabled = true;
    line_break.disabled = true;
  };
  # Misma config pero con el input en la línea de abajo, para terminales angostas
  starshipMultiline = (pkgs.formats.toml { }).generate "starship-multiline.toml" (
    starshipSettings // { line_break.disabled = false; }
  );
in
{
  options = {
    zsh.enable = lib.mkEnableOption "Enables the ZSH shell";
    zsh.multilinePromptBelow = lib.mkOption {
      type = lib.types.int;
      default = 160;
      description = "Terminal width (columns) below which the prompt input moves to its own line";
    };
  };

  config = lib.mkIf config.zsh.enable {
    programs = {
      zsh = {
        enable = true;
        enableCompletion = true;
        history = {
          size = 100000; # entradas en memoria por sesión
          save = 100000; # entradas persistidas en ~/.zsh_history
          ignoreAllDups = false; # en caso de true, si el mismo comando ya está en el historial, borra el viejo en vez de duplicar
          share = true; # todas las sesiones de zsh comparten el mismo historial en tiempo real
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

          # Starship relee $STARSHIP_CONFIG en cada prompt: si la terminal es
          # angosta, usar la variante con line_break para escribir en la línea de abajo
          _starship_pick_layout() {
            if (( COLUMNS < ${toString config.zsh.multilinePromptBelow} )); then
              export STARSHIP_CONFIG=${starshipMultiline}
            else
              unset STARSHIP_CONFIG
            fi
          }
          autoload -Uz add-zsh-hook
          add-zsh-hook precmd _starship_pick_layout
        '';
      };

      # `z foo` jumps to the most used directory matching "foo"; `zi` picks
      # one interactively.
      zoxide = {
        enable = true;
        enableZshIntegration = true;
      };

      # Fuzzy finder keys: Ctrl+R searches history, Ctrl+T inserts a file
      # path, Alt+C changes directory. Colors come from Stylix (theme.nix).
      fzf = {
        enable = true;
        enableZshIntegration = true;
      };

      # Starship - a customizable prompt for any shell
      starship = {
        enable = true;
        settings = starshipSettings;
      };
    };

  };
}
