{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    nemo.enable = lib.mkEnableOption "Enables Nemo as the default GUI file manager";
  };

  config = lib.mkIf config.nemo.enable {
    home.packages = with pkgs; [
      # Bundles nemo-fileroller ("Compress…" / "Extract Here" in the context
      # menu), nemo-python, nemo-emblems and folder-color-switcher.
      nemo-with-extensions
      # nemo-fileroller calls file-roller by store path, but installing it
      # also gives archives a default app (org.gnome.FileRoller.desktop).
      file-roller
      p7zip # 7z and encrypted-zip support for file-roller
      ffmpegthumbnailer # video thumbnails
    ];

    # Mounting and trash rely on services.gvfs, enabled system-wide in
    # modules/core/services.nix.
    xdg.mimeApps.defaultApplications = {
      "inode/directory" = [ "nemo.desktop" ];
      "application/x-gnome-saved-search" = [ "nemo.desktop" ];
    }
    // lib.genAttrs [
      "application/zip"
      "application/vnd.rar"
      "application/x-7z-compressed"
      "application/x-tar"
      "application/x-compressed-tar"
      "application/x-bzip2-compressed-tar"
      "application/x-xz-compressed-tar"
      "application/x-zstd-compressed-tar"
      "application/gzip"
    ] (_: [ "org.gnome.FileRoller.desktop" ]);

    # Sidebar bookmarks
    gtk.gtk3.bookmarks =
      let
        home = config.home.homeDirectory;
      in
      [
        "file://${home}/Downloads"
        "file://${home}/Documents"
        "file://${home}/Pictures"
        "file://${home}/Videos"
        "file://${home}/Music"
        "file://${home}/nixos-config nixos-config"
      ];

    dconf.settings = {
      # "Open in Terminal". Nemo runs this with the folder as its working
      # directory. A bare `ghostty` hands the window to an already-running
      # instance, which ignores that directory; any CLI flag forces a new
      # process, and `inherit` makes it start in the folder Nemo passed.
      "org/cinnamon/desktop/applications/terminal".exec =
        "${config.programs.ghostty.package}/bin/ghostty --working-directory=inherit";

      "org/nemo/preferences" = {
        default-folder-viewer = "list-view";
        show-hidden-files = true;
        date-format = "iso";
        date-font-choice = "auto-mono";
        quick-renames-with-pause-in-between = true;
        close-device-view-on-device-eject = true;
        # Thumbnail files up to 100 MB (default is 10 MB)
        thumbnail-limit = lib.hm.gvariant.mkUint64 (100 * 1024 * 1024);
        # Toolbar buttons
        show-open-in-terminal-toolbar = true;
        show-new-folder-icon-toolbar = true;
        show-home-icon-toolbar = true;
      };
      "org/nemo/preferences/menu-config" = {
        selection-menu-copy-to = true;
        selection-menu-move-to = true;
        selection-menu-make-link = true;
      };
      "org/nemo/list-view" = {
        # Expand folders in place with the arrow, like a tree
        enable-folder-expansion = true;
      };
      "org/nemo/window-state" = {
        start-with-sidebar = true;
        sidebar-width = 200;
      };
    };
  };
}
