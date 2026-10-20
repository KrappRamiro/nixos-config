{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    direnv.enable = lib.mkEnableOption "Enables direnv";
  };

  # Remember to
  # 1. Create .envrc in your project root:
  #
  # -----------------------
  #   #!/usr/bin/env bash
  #   # this is the file .envrc , it runs when you enter the folder with cd
  #   eval "$(devenv direnvrc)"
  #   use devenv
  # -----------------------
  #
  # 2. Allow it:
  #
  #   direnv allow
  #
  # 3. Add .direnv to .gitignore:
  #
  #   echo ".direnv" >> .gitignore
  #
  config = lib.mkIf config.direnv.enable {
    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
    };

    # create-direnv-file [dir]: writes the devenv .envrc from step 1 above
    # into dir (defaults to the current directory). Refuses to overwrite.
    home.packages = [
      (pkgs.writeShellApplication {
        name = "create-direnv-file";
        text = ''
          dir="''${1:-.}"
          if [ ! -d "$dir" ]; then
            echo "create-direnv-file: '$dir' is not a directory" >&2
            exit 1
          fi
          envrc="$dir/.envrc"
          if [ -e "$envrc" ]; then
            echo "create-direnv-file: '$envrc' already exists" >&2
            exit 1
          fi
          cat > "$envrc" <<'EOF'
          #!/usr/bin/env bash
          # this is the file .envrc , it runs when you enter the folder with cd
          eval "$(devenv direnvrc)"
          use devenv
          EOF
          echo "Created $envrc. Run 'direnv allow' in $dir to enable it."
        '';
      })
    ];
  };
}
