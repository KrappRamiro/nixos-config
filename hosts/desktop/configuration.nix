# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
# Nix will match by name and automatically inject the inputs
# from specialArgs into the third parameter of this function
{
  config,
  pkgs,
  inputs,
  ...
}:
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ../../modules/core
    ../../modules/drivers
    ../../modules/nix
  ];

  networking.hostName = "desktop";

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Enable Flakes and the new Nix command-line tool
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # Hyprland Cachix config
    trusted-users = [
      "root"
      "krapp"
    ];
    # Raise substitution parallelism above the defaults (16 jobs / 25
    # connections) to make better use of ample CPU/bandwidth when
    # downloading pre-built packages from the binary cache.
    max-substitution-jobs = 64;
    http-connections = 128;
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    wget
    git
    gcc
  ];

  # Force apps to use Wayland
  environment.sessionVariables = {
    # https://www.reddit.com/r/NixOS/comments/1qct2k7/comment/nzqrzcu/?context=3
    NIXOS_OZONE_WL = "1";

    # Forces Electron apps to use Wayland
    ELECTRON_OZONE_PLATFORM_HINT = "auto";
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.05"; # Did you read the comment?

  # --- Home Manager ---

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    users.krapp = import ./home.nix;
    # On file collisions (e.g. Claude Code writing into a Home-Manager-managed
    # path like ~/.claude/skills/claude-code-home-manager while it's running
    # during a switch), back up the conflicting file instead of hard-failing
    # the whole activation.
    backupFileExtension = "backup";
    overwriteBackup = true;
  };
  # --- ZSH
  # When adding a new shell, always enable the shell system-wide, even if it's already enabled in your Home Manager configuration, otherwise it won't source the necessary files.
  # See https://nixos.wiki/wiki/Command_Shell
  programs.zsh.enable = true;

  # See https://drakerossman.com/blog/wayland-on-nixos-confusion-conquest-triumph
  security.polkit.enable = true;

  # Veila lock screen requires a PAM service for password authentication.
  # Without this, the lock screen starts but rejects the correct password.
  security.pam.services.veila = { };

  security.pam.loginLimits = [
    {
      domain = "*";
      type = "soft";
      item = "nofile";
      value = "65536";
    }
    {
      domain = "*";
      type = "hard";
      item = "nofile";
      value = "65536";
    }
  ];

  # Drivers settings
  core.nix-ld.enable = true;
  core.envfs.enable = true;
  drivers.amdgpu.enable = true;
  fonts.dpi = 109; # Samsung Odyssey CRG9
  drivers.local-hardware-clock.enable = true;
  fstrim.enable = true;
  core.coolercontrol.enable = true;

  # Motherboard: Gigabyte B650 AORUS ELITE AX. Its CPU/chassis fans are
  # exposed through an ITE IT8689E Super-I/O chip that the kernel's it87
  # driver won't claim by default: ACPI reserves its I/O port range, and
  # the chip ID needs to be forced explicitly. Without both options, fans
  # show up as read-only or don't show up at all in CoolerControl.
  boot.kernelModules = [ "it87" ];
  boot.extraModprobeConfig = ''
    options it87 ignore_resource_conflict=1 force_id=0x8689
  '';

  pgadmin.enable = true;
  typst.enable = true;
  doctl.enable = true;
  vlc.enable = true;
  calibre-kindle.enable = true;
  nix-du.enable = true;
}
