{ pkgs, ... }: {
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        # Shows battery charge of connected devices on supported
        # Bluetooth adapters. Defaults to 'false'.
        Experimental = true;
        # When enabled other devices can connect faster to us, however
        # the tradeoff is increased power consumption. Defaults to
        # 'false'.
        FastConnectable = true;
      };
      Policy = {
        # Enable all controllers when they are found. This includes
        # adapters present on start as well as adapters that are plugged
        # in later on. Defaults to 'true'.
        AutoEnable = true;
      };
    };
  };

  # systemd-rfkill persists rfkill state across reboots. If bluetooth ever
  # got soft-blocked (via `bluetoothctl power off` or similar), it stays
  # blocked forever — and `powerOnBoot = true` can't help because the
  # block happens before bluetoothd starts. This oneshot unblocks it
  # before bluetoothd, every boot.
  systemd.services.bluetooth-unblock = {
    description = "Unblock Bluetooth via rfkill before bluetoothd starts";
    before = [ "bluetooth.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.util-linux}/bin/rfkill unblock bluetooth";
      RemainAfterExit = true;
    };
  };
}
