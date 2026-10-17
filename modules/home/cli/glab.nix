{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    glab.enable = lib.mkEnableOption "Enables GitLab CLI (glab)";
    glab.host = lib.mkOption {
      type = lib.types.str;
      default = "gitlab.com";
      description = "GitLab host to configure";
    };
  };

  config = lib.mkIf config.glab.enable {
    home.packages = [ pkgs.glab ];

    # glab requires config.yml to be writable (mode 600), so xdg.configFile
    # (read-only store symlink) doesn't work. Write it via activation instead,
    # only on first deploy so user edits and `glab auth login` writes are preserved.
    home.activation.glabConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      _glab_config="$HOME/.config/glab-cli/config.yml"
      if [ ! -f "$_glab_config" ]; then
        $DRY_RUN_CMD mkdir -p "$HOME/.config/glab-cli"
        if [ -z "''${DRY_RUN_CMD:-}" ]; then
          install -m 600 /dev/null "$_glab_config"
          printf '%s\n' \
            'git_protocol: ssh' \
            'api_protocol: https' \
            'editor: ""' \
            'no_prompt: false' \
            'output_format: text' \
            'check_update: false' \
            'hosts:' \
            '  ${config.glab.host}:' \
            '    git_protocol: ssh' \
            '    api_protocol: https' \
            > "$_glab_config"
        fi
      fi
    '';
  };
}
