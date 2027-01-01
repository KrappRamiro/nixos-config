{ ... }: {
  home.stateVersion = "25.05";

  imports = [
    ../../modules/home
  ];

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
  tidal.enable = true;
  sone.enable = true;
  sway = {
    enable = true;
    swayidle.enable = false;
    swaylock.enable = false; # Veila is the lock screen
    wallpapers = ../../assets/wallpapers;
  };
  veila = {
    enable = true;

    wallpaper = ../../assets/veila-lock.jpg;

    avatar = ../../assets/avatar.png;

    idleLock = false; # no automatic lock after inactivity on this machine

    lockOnLidClose = false; # closing the lid does not lock on this machine
  };
  kanshi.enable = true;
  waybar = {
    enable = true;

    battery.enable = true;

    hibernate.enable = true;

    chargeProfiles.enable = true;
  };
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
  swayr.enable = true; # sway window tree in rofi (F13)
  tealdeer.enable = true;
  screenshotin.enable = true;
  docker.enable = true;
  swaync.enable = true; # notification center
  wifiPicker.enable = true; # rofi Wi-Fi list (nm-applet chokes on many networks)
  clipboard.enable = true; # clipboard history (text and images)
  nightLight.enable = true; # warm screen colors after sunset
  nixIndex.enable = true; # comma and "which package has this command"
  osd = {
    enable = true;
    media.backend = "swaync";
  };
  voiceFilter.enable = true;
  claude = {
    enable = true;
    # Real ~/.claude/projects folder, so cloud memory can move memories to the account.
    projectsDir = null;
    # Personal-only machine: no second login.
    workAccount.enable = false;
    autoUpdate.enable = true;
    mcp.cloudflare.enable = true;
  };
  # claude-local: Claude Code against the LLMs served by desktop (on the home
  # LAN). Copy desktop's /var/lib/llama-models/api-key to
  # ~/.config/local-llm/api-key first.
  localLlm = {
    enable = true;
    url = "http://192.168.1.47:8091";
  };
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  oci.enable = true;
  # calibre comes from calibre-kindle in configuration.nix (with unrar support)
  steam = {
    enable = true;
    jackboxUtility.enable = true;
    wormsWmdFix.enable = true;
  };
  bluetoothFiles.enable = true;
  fonts.enable = true;
}
