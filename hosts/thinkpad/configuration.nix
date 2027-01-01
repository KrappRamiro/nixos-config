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

  networking = {
    hostName = "thinkpad";

    # The Mosquitto broker from ~/dev/fak/fak-supporting (docker compose)
    # listens on 1883, and the ESP32 devices on the home LAN connect to it.
    # Accept that port only from the LAN subnet, so it stays closed on any
    # other network the laptop joins. Same pattern as modules/nix/local-llm.nix.
    firewall = {
      extraCommands = ''
        iptables -A nixos-fw -p tcp -s 192.168.1.0/24 --dport 1883 -j nixos-fw-accept
      '';
      extraStopCommands = ''
        iptables -D nixos-fw -p tcp -s 192.168.1.0/24 --dport 1883 -j nixos-fw-accept || true
      '';
    };
  };

  system.stateVersion = "25.05";

  home-manager.users.krapp = import ./home.nix;

  # Suspend-then-hibernate: how long to stay suspended before hibernating.
  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = "2h";

    # Hibernate powers off like `poweroff` (ACPI S5) instead of entering the
    # firmware's S4 state. In S4 the USB controllers (XHC0-4) and GPP9 are
    # armed as wake sources, and the laptop woke itself about 30 s after
    # every hibernation, so the low-battery hibernate loop drained it to 0%.
    # The power button still resumes the saved image.
    HibernateMode = "shutdown";
  };

  # btrbk does not create its snapshot directory.
  systemd.tmpfiles.rules = [ "d /home/.snapshots 0755 root root -" ];

  services = {
    logind.settings.Login = {
      # Closing the lid while on external power (docked to the monitor) does
      # nothing: no suspend and no lock. On battery it still suspends.
      HandleLidSwitchExternalPower = "ignore";

      # Short press on the power button suspends, then hibernates after the
      # delay set in systemd.sleep above. Pressing it again wakes the machine
      # (the ACPI power button is always a wake source). Holding it for ~4 s
      # still forces a hard power-off in firmware.
      HandlePowerKey = "suspend-then-hibernate";

      # Closing the lid on battery suspends too, and after two hours asleep
      # (see systemd.sleep above) the machine hibernates, so a forgotten
      # laptop in a bag stops draining the battery.
      HandleLidSwitch = "suspend-then-hibernate";
    };

    # Hourly read-only snapshots of /home, kept on the same disk under
    # /home/.snapshots: every snapshot for 2 days, then one per day for 14
    # days and one per week for 4 weeks. To get a file back, copy it out of
    # /home/.snapshots/home.<date>/krapp/... Snapshots share unchanged data
    # with the live files, so they only cost space for what changed.
    # Not a backup: they live on the same disk.
    btrbk.instances.home = {
      onCalendar = "hourly";
      settings = {
        snapshot_dir = "/home/.snapshots";
        snapshot_preserve_min = "2d";
        snapshot_preserve = "14d 4w";
        subvolume."/home".snapshot_name = "home";
      };
    };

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
    # Battery thresholds keep charge between 70-80% to extend battery lifespan.
    # Single source of truth: the waybar charge menu and `just battery-longevity`
    # run `tlp setcharge` without numbers, which reapplies these values.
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

        START_CHARGE_THRESH_BAT0 = 70;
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

    # acpi_tad registers the firmware's ACPI alarm clock as rtc0, and the
    # kernel's wake alarm (used by suspend-then-hibernate's timer) always
    # takes rtc0. That alarm fires but does not wake the machine from
    # s2idle, so the laptop never woke to hibernate. Without acpi_tad,
    # rtc_cmos becomes rtc0, and it can wake from s2idle.
    blacklistedKernelModules = [ "acpi_tad" ];

    # Hibernation: swap is a dedicated partition (not a btrfs swapfile), so no
    # resume_offset is needed, just point the kernel at it directly.
    resumeDevice = "/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a";

    kernelParams = [ "resume=/dev/disk/by-uuid/0e6cf613-889b-4ef1-9746-deacab50f53a" ];
  };

  # Ryzen 5 PRO 7535U has AMD Radeon 660M (RDNA 2) integrated graphics
  drivers.amdgpu = {
    enable = true;
    lact.enable = true;
  };
  fonts.dpi = 162; # 14" 1920x1200

  programs = {
    steam = {
      enable = true;
      remotePlay.openFirewall = true;
      # Proton GE as a Steam compatibility tool, updated with `just update`
      # instead of downloaded by hand.
      extraCompatPackages = [ pkgs.proton-ge-bin ];
    };

    # CPU governor and priority boost while a game runs: `gamemoderun %command%`.
    gamemode.enable = true;

    # Launch option examples are in modules/home/gui/steam.nix.
    # Leave capSysNice off: Steam's sandbox drops capabilities, so gamescope exits there with "failed to inherit capabilities".
    gamescope.enable = true;
  };

  fingerprint-scanner.enable = true;
  pgadmin.enable = true;
  typst.enable = true;
  doctl.enable = true;
  vlc.enable = true;
  calibre-kindle.enable = true;
  nix-du.enable = true;
}
