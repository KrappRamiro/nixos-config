{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    ghostty.enable = lib.mkEnableOption "Enables ghostty, a terminal emulator";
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
        font-feature = "calt";
        # Colors come from Stylix (theme.nix). zsh sets the cursor shape per vi
        # mode (zsh.nix), so Ghostty must not force a bar at the prompt.
        shell-integration-features = "no-cursor";
        # Long commands that finish while the window is unfocused send a
        # desktop notification (SwayNC).
        notify-on-command-finish = "unfocused";
        notify-on-command-finish-after = "30s";
        # Ghostty binds ctrl+enter to fullscreen by default, which swallows it
        # before TUIs like Claude Code see it. Sway's F11 does fullscreen.
        keybind = [ "ctrl+enter=unbind" ];
      };
      # systemd.enable defaults to true on Linux: it installs the user service
      # and D-Bus activation file, so `ghostty +new-window` (sway.nix) opens a
      # window in the running instance, starting it first if needed.
    };
  };
}
