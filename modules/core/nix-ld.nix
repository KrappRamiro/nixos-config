{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.core.nix-ld.enable = lib.mkEnableOption "nix-ld for running dynamically-linked binaries";

  config = lib.mkIf config.core.nix-ld.enable {
    programs.nix-ld = {
      enable = true;
      libraries = lib.mkMerge [
        (with pkgs; [
          stdenv.cc.cc
          zlib

          # GTK and Flutter apps downloaded as plain binaries: the AppImage list lacks several of these.
          atk
          cairo
          fontconfig
          gdk-pixbuf
          glib
          gst_all_1.gst-plugins-base
          gst_all_1.gstreamer
          gtk3
          harfbuzz
          libepoxy
          libgcrypt
          libglvnd
          libgpg-error
          lz4
          pango
        ])

        # nixpkgs' own list for running AppImages: about 100 common libraries (X11, Wayland, audio, SDL2, Vulkan, NSS).
        # When two packages have the same file, the first one wins, so this list goes last (`mkAfter`).
        # Its curl lacks the CURL_OPENSSL_4 symbols, and its systemd and util-linux are minimal builds: they must not replace NixOS's defaults.
        # The list is internal to nixpkgs, so an update can change it.
        # If it ever breaks evaluation, drop this line and add what is needed above.
        (lib.mkAfter (pkgs.appimageTools.defaultFhsEnvArgs.multiPkgs pkgs))
      ];
    };
  };
}
