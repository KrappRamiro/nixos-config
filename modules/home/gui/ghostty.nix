{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    ghostty.enable =
      lib.mkEnableOption "Enables ghostty, a terminal emulator";
  };

  config = lib.mkIf config.ghostty.enable {
    programs.ghostty = {
      enable = true;
      enableZshIntegration = true;
      # After deploying changes, reload the config in a running Ghostty window with Ctrl+Shift+,
      settings = {
        command = "${pkgs.zsh}/bin/zsh";
        font-family = "FiraCode Nerd Font";
        font-size = 14;
        mouse-scroll-multiplier = 5;
        theme = "Gruvbox Dark Hard";
        font-feature = "calt";
      };
    };
  };
}
