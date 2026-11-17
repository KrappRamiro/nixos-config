{
  pkgs,
  lib,
  config,
  ...
}:
let
  starshipSettings = {
    add_newline = false;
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
        # Vim keys. zsh already picks vi mode when $EDITOR contains "vi"; say it explicitly
        defaultKeymap = "viins";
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

          # Esc switches to normal mode after 10 ms instead of the default 400 ms
          KEYTIMEOUT=1

          zmodload zsh/terminfo
          for km in viins vicmd; do
            bindkey -M $km "$terminfo[kcuu1]" history-substring-search-up
            bindkey -M $km "$terminfo[kcud1]" history-substring-search-down
            bindkey -M $km '^[[A' history-substring-search-up
            bindkey -M $km '^[[B' history-substring-search-down
            # Arrows with any modifier combo (2 Shift, 3 Alt, 5 Ctrl, 6 Ctrl+Shift,
            # and so on). Unbound, zsh reads "ESC [ 1 ; 3 D" key by key: ESC
            # enters normal mode and D deletes to the end of the line.
            for mod in {2..8}; do
              bindkey -M $km "^[[1;''${mod}D" vi-backward-word
              bindkey -M $km "^[[1;''${mod}C" vi-forward-word
              bindkey -M $km "^[[1;''${mod}A" history-substring-search-up
              bindkey -M $km "^[[1;''${mod}B" history-substring-search-down
            done
          done
          # Cursor shape per vi mode, like Neovim: bar in insert, block in
          # normal. add-zle-hook-widget keeps starship's keymap-select hook.
          _cursor_shape() {
            if [[ $KEYMAP == vicmd ]]; then printf '\e[2 q'; else printf '\e[6 q'; fi
          }
          autoload -Uz add-zle-hook-widget
          add-zle-hook-widget keymap-select _cursor_shape
          add-zle-hook-widget line-init _cursor_shape

          bindkey -M vicmd 'k' history-substring-search-up
          bindkey -M vicmd 'j' history-substring-search-down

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
