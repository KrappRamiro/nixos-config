{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    yazi.enable = lib.mkEnableOption "Enables yazi, a terminal file manager";
  };

  config = lib.mkIf config.yazi.enable {
    programs.yazi = {
      enable = true;
      enableZshIntegration = true;
      # `y` opens yazi and cds the shell into wherever you quit it.
      # Pinned explicitly: with stateVersion < 26.05 the default is `yy`.
      shellWrapperName = "y";

      # The nixpkgs wrapper already bundles the preview deps (ffmpeg,
      # poppler, 7zz, fd, ripgrep, fzf, zoxide, imagemagick, chafa, resvg).
      # These are only for plugins.
      extraPackages = with pkgs; [
        ouch # ouch.yazi: archive preview + compression
        util-linux # mount.yazi: lsblk, eject (udisksctl comes from udisks2)
        udisks
      ];

      plugins = {
        inherit (pkgs.yaziPlugins)
          chmod
          mount
          ouch
          smart-enter
          smart-paste
          ;
        full-border = {
          package = pkgs.yaziPlugins.full-border;
          setup = true;
        };
        git = {
          package = pkgs.yaziPlugins.git;
          setup = true;
        };
      };

      settings = {
        mgr = {
          show_hidden = true;
          sort_dir_first = true;
          linemode = "size";
        };
        plugin = {
          # Git status signs in the file list (git.yazi)
          prepend_fetchers = [
            {
              url = "*";
              run = "git";
              group = "git";
            }
            {
              url = "*/";
              run = "git";
              group = "git";
            }
          ];
          prepend_previewers = [
            {
              mime = "application/{*zip,tar,bzip2,7z*,rar,xz,zstd,java-archive}";
              run = "ouch";
            }
          ];
        };
      };

      keymap.mgr.prepend_keymap = [
        {
          on = "l";
          run = "plugin smart-enter";
          desc = "Enter the child directory, or open the file";
        }
        {
          on = "<Enter>";
          run = "plugin smart-enter";
          desc = "Enter the child directory, or open the file";
        }
        {
          on = "p";
          run = "plugin smart-paste";
          desc = "Paste into the hovered directory or CWD";
        }
        {
          on = "C";
          run = "plugin ouch";
          desc = "Compress selected files";
        }
        {
          on = [
            "c"
            "m"
          ];
          run = "plugin chmod";
          desc = "Chmod selected files";
        }
        {
          on = "M";
          run = "plugin mount";
          desc = "Mount / unmount / eject drives";
        }
        {
          on = [
            "g"
            "r"
          ];
          run = ''shell -- ya emit cd "$(git rev-parse --show-toplevel)"'';
          desc = "Go to the root of the current git repo";
        }
        {
          on = "!";
          run = ''shell "$SHELL" --block'';
          desc = "Open a shell here";
        }
      ];
    };
  };
}
