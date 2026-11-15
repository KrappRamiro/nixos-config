# Settings every host shares, NixOS or not. Hosts keep their own
# home.stateVersion and module toggles in hosts/<host>/home.nix.
_: {
  home = {
    username = "krapp";

    homeDirectory = "/home/krapp";

    sessionVariables = {
      EDITOR = "kvim";
      NIXOS_OZONE_WL = "1";
    };
  };

  programs.home-manager.enable = true;

  # --- XDG --- #
  # XDG config for default applications.
  # To know the type of a file, do:
  #    file --mime-type -b $file_name
  #
  # See https://wiki.nixos.org/wiki/Default_applications
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # Web browser
      "text/html" = "firefox.desktop";
      "x-scheme-handler/http" = "firefox.desktop";
      "x-scheme-handler/https" = "firefox.desktop";
      "x-scheme-handler/about" = "firefox.desktop";
      "x-scheme-handler/unknown" = "firefox.desktop";
    };
  };
}
