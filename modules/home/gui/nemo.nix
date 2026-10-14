{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    nemo.enable = lib.mkEnableOption "Enables Nemo as the default GUI file manager";
  };

  config = lib.mkIf config.nemo.enable {
    home.packages = [pkgs.nemo-with-extensions];

    # Mounting, trash and thumbnails rely on services.gvfs and
    # services.tumbler, enabled system-wide in modules/core/services.nix.
    xdg.mimeApps.defaultApplications = {
      "inode/directory" = ["nemo.desktop"];
      "application/x-gnome-saved-search" = ["nemo.desktop"];
    };

    # "Open in Terminal" from Nemo's context menu
    dconf.settings."org/cinnamon/desktop/applications/terminal".exec = "ghostty";
  };
}
