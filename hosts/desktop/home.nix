{ ... }: {
  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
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
  alacritty.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  tidal.enable = true;
  sone.enable = true;
  sway = {
    enable = true;
    # swayidle and swaylock disabled on desktop (no battery, no auto-lock needed)
    swayidle.enable = false;
    swaylock.enable = false;
    wallpapers = ../../assets/wallpapers;
  };
  veila = {
    enable = true;

    wallpaper = ../../assets/veila-lock.jpg;

    avatar = ../../assets/avatar.png;

    idleLock = false; # no automatic lock after inactivity on this machine
  };
  waybar.enable = true;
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
  # claude-local: Claude Code against the local LLMs served by this machine.
  localLlm = {
    enable = true;
    apiKeyFile = "/var/lib/llama-models/api-key";
    overnight.enable = true;
  };
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  oci.enable = true;
  # calibre comes from calibre-kindle in configuration.nix (with unrar support)
  bluetoothFiles.enable = true;
  fonts.enable = true;
}
