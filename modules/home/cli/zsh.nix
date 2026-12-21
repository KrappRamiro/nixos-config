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
  options.zsh = {
    enable = lib.mkEnableOption "Enables the ZSH shell";
    multilinePromptBelow = lib.mkOption {
      type = lib.types.int;
      default = 160;
      description = "Terminal width (columns) below which the prompt input moves to its own line";
    };
    gitAutoFetchInterval = lib.mkOption {
      type = lib.types.int;
      default = 600;
      description = "Minimum seconds between background `git fetch` runs in the same repo, triggered by the prompt";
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

          # Background `git fetch --all` when a prompt shows inside a repo, like an IDE's autofetch.
          # Adapted from oh-my-zsh's git-auto-fetch plugin, but hooked on precmd instead of replacing the zle-line-init widget, which add-zle-hook-widget above owns.
          # The mtime of .git/FETCH_LOG throttles it per repo, so a new terminal or a cd into a repo fetches at most once per interval.
          # BatchMode and GIT_TERMINAL_PROMPT=0 keep it from ever asking for a passphrase or password.
          # --no-write-fetch-head leaves .git/FETCH_HEAD to the user's own `git pull`.
          # Without it, a pull typed right after the prompt races this fetch for that file and fails with "Cannot rebase onto multiple branches".
          # `git-auto-fetch` toggles it for the current repo (creates or removes .git/NO_AUTO_FETCH).
          zmodload zsh/datetime
          zmodload -F zsh/stat b:zstat
          _git_auto_fetch() {
            (
              local gitdir lastrun
              gitdir="$(command git rev-parse --git-dir 2>/dev/null)" || return 0
              [[ -w $gitdir && ! -f $gitdir/NO_AUTO_FETCH ]] || return 0
              [[ ! -f $gitdir/FETCH_LOG || -w $gitdir/FETCH_LOG ]] || return 0
              lastrun="$(zstat +mtime "$gitdir/FETCH_LOG" 2>/dev/null || echo 0)"
              (( EPOCHSECONDS - lastrun >= ${toString config.zsh.gitAutoFetchInterval} )) || return 0
              # Touch the log first, so a second terminal in the same repo skips this round.
              date -R >! "$gitdir/FETCH_LOG"
              GIT_SSH_COMMAND="command ssh -o BatchMode=yes" GIT_TERMINAL_PROMPT=0 \
                command git fetch --all --no-write-fetch-head >>! "$gitdir/FETCH_LOG" 2>&1
            ) &|
          }
          add-zsh-hook precmd _git_auto_fetch
          git-auto-fetch() {
            local gitdir
            gitdir="$(command git rev-parse --git-dir 2>/dev/null)" || { print -u2 "not a git repository"; return 1; }
            if [[ -f $gitdir/NO_AUTO_FETCH ]]; then
              command rm "$gitdir/NO_AUTO_FETCH" && print -P "%F{green}auto-fetch enabled%f"
            else
              command touch "$gitdir/NO_AUTO_FETCH" && print -P "%F{red}auto-fetch disabled%f"
            fi
          }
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
