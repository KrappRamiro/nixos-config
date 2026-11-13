{
  config,
  pkgs,
  inputs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/core
    ../../modules/drivers
    ../../modules/nix
  ];

  networking.hostName = "thinkpad";

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Enable Flakes and the new Nix command-line tool
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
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

  environment.systemPackages = with pkgs; [
    wget
    git
    gcc
  ];

  # Force apps to use Wayland
  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    ELECTRON_OZONE_PLATFORM_HINT = "auto";
  };

  system.stateVersion = "25.05";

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

  programs.zsh.enable = true;
  security.polkit.enable = true;

  # Veila lock screen requires a PAM service for password authentication.
  security.pam.services.veila = { };

  # When the lid closes while external power/monitor is connected, tell logind
  # to send a Lock signal instead of suspending. Veila's bindswitch handles the
  # actual locking at the Sway level regardless, but this prevents unwanted
  # suspend when docked.
  services.logind.settings.Login.HandleLidSwitchExternalPower = "lock";

  # Short press on the power button suspends; pressing it again wakes the
  # machine (the ACPI power button is always a wake source). Holding it for
  # ~4 s still forces a hard power-off in firmware.
  services.logind.settings.Login.HandlePowerKey = "suspend";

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

  core.nix-ld.enable = true;
  core.envfs.enable = true;

  # ThinkPad special keys (volume, brightness, mic mute)
  boot.kernelModules = [ "thinkpad_acpi" ];

  # Hibernation: swap is a dedicated partition (not a btrfs swapfile), so no
  # resume_offset is needed, just point the kernel at it directly.
  boot.resumeDevice = "/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a";
  boot.kernelParams = [ "resume=/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a" ];

  # Allow the video group to write to the mic mute LED sysfs (for keybinding sync)
  services.udev.extraRules = ''
    SUBSYSTEM=="leds", KERNEL=="platform::micmute", ACTION=="add", \
      RUN+="${pkgs.coreutils}/bin/chgrp video /sys/class/leds/platform::micmute/brightness", \
      RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/leds/platform::micmute/brightness"
  '';

  # Laptop power management (AMD-friendly)
  # Battery thresholds keep charge between 40-80% to extend battery lifespan.
  # CHARGE_BEHAVIOUR resets to "auto" on boot in case "inhibit-charge" was set manually
  # via `just battery-ac-only` (which persists across reboots on this ThinkPad).
  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";

      CPU_ENERGY_PERF_POLICY_ON_BAT = "power";
      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";

      CPU_MIN_PERF_ON_AC = 0;
      CPU_MAX_PERF_ON_AC = 100;
      CPU_MIN_PERF_ON_BAT = 0;
      CPU_MAX_PERF_ON_BAT = 30;

      START_CHARGE_THRESH_BAT0 = 50;
      STOP_CHARGE_THRESH_BAT0 = 80;
      CHARGE_BEHAVIOUR_BAT0 = "auto";

      # TLP enables Wi-Fi power saving on battery by default, which causes
      # latency spikes and stalls on the ath11k (QCNFA765) card.
      WIFI_PWR_ON_AC = "off";
      WIFI_PWR_ON_BAT = "off";
    };
  };

  # Hardware clock (useful if dual-booting with Windows)
  drivers.local-hardware-clock.enable = true;

  # Ryzen 5 PRO 7535U has AMD Radeon 660M (RDNA 2) integrated graphics
  drivers.amdgpu.enable = true;
  fonts.dpi = 162; # 14" 1920x1200

  programs.steam.enable = true;
  programs.steam.remotePlay.openFirewall = true;
  programs.gamemode.enable = true;

  fingerprint-scanner.enable = true;
  pgadmin.enable = true;
  typst.enable = true;
  doctl.enable = true;
  vlc.enable = true;
  calibre-kindle.enable = true;
  nix-du.enable = true;
}
