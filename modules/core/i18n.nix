{
  config,
  pkgs,
  inputs,
  ...
}: {
  # Set your time zone.
  time.timeZone = "America/Argentina/Buenos_Aires";

  # Select internationalisation properties.
  i18n = {
    defaultLocale = "en_US.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "es_AR.UTF-8";
      LC_IDENTIFICATION = "es_AR.UTF-8";
      LC_MEASUREMENT = "es_AR.UTF-8";
      LC_MONETARY = "es_AR.UTF-8";
      LC_NAME = "es_AR.UTF-8";
      LC_NUMERIC = "es_AR.UTF-8";
      LC_PAPER = "es_AR.UTF-8";
      LC_TELEPHONE = "es_AR.UTF-8";
      LC_TIME = "es_AR.UTF-8";
    };
  };
  # Configure keymap in X11 and Wayland
  # To understand what options are valid here, see the output of
  #    cat $(nix-build --no-out-link '<nixpkgs>' -A xkeyboard_config)/etc/X11/xkb/rules/base.lst
  services.xserver.xkb = {
    layout = "us";
    # altgr-intl: US layout where Right Alt acts as AltGr — Right Alt+a/e/i/o/u/n → á/é/í/ó/ú/ñ
    variant = "altgr-intl";
  };
}
