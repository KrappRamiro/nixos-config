{
  pkgs,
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

  system.stateVersion = "25.05";

  home-manager.users.krapp = import ./home.nix;

  services = {
    # Closing the lid while on external power (docked to the monitor) does
    # nothing: no suspend and no lock. On battery it still suspends.
    logind.settings.Login.HandleLidSwitchExternalPower = "ignore";

    # Short press on the power button suspends; pressing it again wakes the
    # machine (the ACPI power button is always a wake source). Holding it for
    # ~4 s still forces a hard power-off in firmware.
    logind.settings.Login.HandlePowerKey = "suspend";

    # Monthly btrfs scrub: reads every block and checks it against its
    # checksum, so silent disk corruption is found (and reported in the
    # journal) instead of surfacing when a file is opened. /, /home and
    # /nix are subvolumes of one filesystem, so scrubbing / covers all.
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = [ "/" ];
    };

    # Firmware updates (BIOS, dock, SSD) from LVFS. Nothing is flashed
    # automatically: check with `fwupdmgr get-updates`, apply with
    # `fwupdmgr update`.
    fwupd.enable = true;

    # Allow the video group to write to the mic mute LED sysfs (for keybinding sync)
    udev.extraRules = ''
      SUBSYSTEM=="leds", KERNEL=="platform::micmute", ACTION=="add", \
        RUN+="${pkgs.coreutils}/bin/chgrp video /sys/class/leds/platform::micmute/brightness", \
        RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/leds/platform::micmute/brightness"
    '';

    # Laptop power management (AMD-friendly)
    # Battery thresholds keep charge between 40-80% to extend battery lifespan.
    # CHARGE_BEHAVIOUR resets to "auto" on boot in case "inhibit-charge" was set manually
    # via `just battery-ac-only` (which persists across reboots on this ThinkPad).
    tlp = {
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
  };

  core.nix-ld.enable = true;
  core.envfs.enable = true;

  boot = {
    # ThinkPad special keys (volume, brightness, mic mute)
    kernelModules = [ "thinkpad_acpi" ];

    # Hibernation: swap is a dedicated partition (not a btrfs swapfile), so no
    # resume_offset is needed, just point the kernel at it directly.
    resumeDevice = "/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a";

    kernelParams = [ "resume=/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a" ];
  };

  # Ryzen 5 PRO 7535U has AMD Radeon 660M (RDNA 2) integrated graphics
  drivers.amdgpu.enable = true;
  fonts.dpi = 162; # 14" 1920x1200

  programs = {
    steam.enable = true;

    steam.remotePlay.openFirewall = true;

    gamemode.enable = true;
  };

  fingerprint-scanner.enable = true;
  pgadmin.enable = true;
  typst.enable = true;
  doctl.enable = true;
  vlc.enable = true;
  calibre-kindle.enable = true;
  nix-du.enable = true;
}
