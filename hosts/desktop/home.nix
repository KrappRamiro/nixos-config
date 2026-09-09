{pkgs, ...}: {
  home.username = "krapp";
  home.homeDirectory = "/home/krapp";

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "25.05";

  home.packages = [];

  home.file = {};

  home.sessionVariables = {
    EDITOR = "kvim";
    NIXOS_OZONE_WL = "1";
  };

  programs.home-manager.enable = true;

  imports = [
    ../../modules/home
  ];

  # --- XDG --- #
  # XDG config for default applications.
  # To know the type of a file, do:
  #    file --mime-type -b $file_name
  #
  # See https://wiki.nixos.org/wiki/Default_applications
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # File explorer
      "inode/directory" = ["nemo.desktop"];
      "application/x-gnome-saved-search" = ["nemo.desktop"];

      # Web browser
      "text/html" = "firefox.desktop";
      "x-scheme-handler/http" = "firefox.desktop";
      "x-scheme-handler/https" = "firefox.desktop";
      "x-scheme-handler/about" = "firefox.desktop";
      "x-scheme-handler/unknown" = "firefox.desktop";
    };
  };
  xdg.desktopEntries.nemo = {
    name = "Nemo";
    exec = "${pkgs.nemo-with-extensions}/bin/nemo";
  };

  # Setting up the default terminal emulator for Nemo
  dconf = {
    settings = {
      "org/cinnamon/desktop/applications/terminal" = {
        exec = "ghostty";
      };
    };
  };

  # --- Enabling or disabling apps --- #

  gh.enable = true;
  git.enable = true;
  k8s.enable = true;
  monitoring.enable = true;
  networking.enable = true;
  systools.enable = true;
  useful.enable = true;
  zsh.enable = true;
  eza.enable = true;
  grip.enable = true;
  alacritty.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  sway = {
    enable = true;
    # swayidle and swaylock disabled on desktop (no battery, no auto-lock needed)
    swayidle.enable = false;
    swaylock.enable = false;
    wallpapers = ../../assets/wallpapers;
  };
  veila.enable = true;
  waybar.enable = true;
  firefox.enable = true;
  programs.firefox.languagePacks = [ "es-AR" "en-US" ];
  programs.firefox.profiles.personal = {
    id = 0;
    isDefault = true;
    settings = {
      "browser.startup.page" = 3; # 0=blank, 1=homepage, 3=última sesión
    };
  };
  rofi.enable = true;
  tealdeer.enable = true;
  screenshotin.enable = true;
  docker.enable = true;
  mako.enable = true;
  claude.enable = true;
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  calibre.enable = true;
  bluetoothFiles.enable = true;
  fonts.enable = true;
}
