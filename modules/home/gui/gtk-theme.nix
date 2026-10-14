{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    gtkTheme.enable = lib.mkEnableOption "Enables a dark Gruvbox GTK theme, matching Ghostty";
  };

  config = lib.mkIf config.gtkTheme.enable {
    gtk = {
      enable = true;
      colorScheme = "dark";
      theme = {
        name = "Gruvbox-Dark";
        package = pkgs.gruvbox-gtk-theme;
      };
      iconTheme = {
        name = "Gruvbox-Plus-Dark";
        package = pkgs.gruvbox-plus-icons;
      };
      # Before stateVersion 26.05, HM forces the GTK 3 theme onto GTK 4 apps
      # through a CSS workaround, which breaks libadwaita apps (overskride).
      # GTK 4 apps still go dark through colorScheme.
      gtk4.theme = null;
    };
  };
}
