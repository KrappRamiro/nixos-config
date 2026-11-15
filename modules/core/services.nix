_: {
  # Services to start
  services = {
    libinput.enable = true; # Input Handling
    fstrim.enable = true; # SSD Optimizer
    gvfs.enable = true; # For Mounting USB & More
    openssh = {
      enable = true; # Enable SSH
      settings = {
        PermitRootLogin = "no"; # Prevent root from SSH login
        # Keys only. Port 22 is open on every network the machine joins,
        # so a password login would be exposed to brute forcing. Allowed
        # keys are listed in users.nix.
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
      ports = [ 22 ];
    };
    # blueman disabled — replaced by waybar bluetooth module + overskride GUI
    blueman.enable = false;
    tumbler.enable = true; # Image/video preview
    gnome.gnome-keyring.enable = true;
    # Battery levels over D-Bus: WirePlumber reports Bluetooth headset
    # battery through it, and Firefox queries it.
    upower.enable = true;

    # storage S.M.A.R.T.
    smartd = {
      enable = true;
      autodetect = true;
    };
  };
}
