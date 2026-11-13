{ ... }: {
  home.username = "krapp";
  home.homeDirectory = "/home/krapp";
  home.stateVersion = "25.05";

  home.packages = [ ];

  home.file = { };

  home.sessionVariables = {
    EDITOR = "kvim";
    NIXOS_OZONE_WL = "1";
  };

  programs.home-manager.enable = true;

  imports = [
    ../../modules/home
  ];

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "firefox.desktop";
      "x-scheme-handler/http" = "firefox.desktop";
      "x-scheme-handler/https" = "firefox.desktop";
      "x-scheme-handler/about" = "firefox.desktop";
      "x-scheme-handler/unknown" = "firefox.desktop";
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
  yazi.enable = true;
  nemo.enable = true;
  gtkTheme.enable = true;
  grip.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  sway = {
    enable = true;
    swayidle.enable = false;
    swaylock.enable = true;
    wallpapers = ../../assets/wallpapers;
  };
  veila.enable = true;
  veila.wallpaper = ../../assets/veila-lock.jpg;
  veila.avatar = ../../assets/avatar.png;
  veila.idleLock = false; # no automatic lock after inactivity on this machine
  veila.lockOnLidClose = false; # closing the lid does not lock on this machine
  kanshi.enable = true;
  waybar.enable = true;
  waybar.battery.enable = true;
  waybar.hibernate.enable = true;
  waybar.chargeProfiles.enable = true;
  batteryAlarm = {
    enable = true;
    pciDevice = "0000:74:00.6"; # Ryzen HD Audio (ALC257 speakers)
  };
  firefox.enable = true;
  programs.firefox.languagePacks = [
    "es-AR"
    "en-US"
  ];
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
  swaync.enable = true; # notification center (replaces mako)
  osd.enable = true;
  voiceFilter.enable = true;
  claude.enable = true;
  claude.cloudflareMcp.enable = true;
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  # calibre comes from calibre-kindle in configuration.nix (with unrar support)
  steam.enable = true;
  bluetoothFiles.enable = true;
  fonts.enable = true;
}
