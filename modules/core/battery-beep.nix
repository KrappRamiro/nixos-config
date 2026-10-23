{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.core.battery-beep;
in
{
  options.core.battery-beep = {
    enable = lib.mkEnableOption "a buzzer alarm that beeps while the battery is discharging below a threshold";

    threshold = lib.mkOption {
      type = lib.types.ints.between 1 100;
      default = 20;
      description = "Battery percentage below which the buzzer starts beeping.";
    };

    battery = lib.mkOption {
      type = lib.types.str;
      default = "BAT0";
      description = "Name of the battery under /sys/class/power_supply.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Laptops without a pcspkr expose the buzzer through the HDA codec as an
    # input device ("HDA Digital PCBeep"). Its eventN number changes between
    # boots, so give it (or a real "PC Speaker") a stable path.
    services.udev.extraRules = ''
      SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="HDA Digital PCBeep|PC Speaker", SYMLINK+="input/pcbeep"
    '';

    systemd.services.battery-beep = {
      description = "Beep while the battery is low and discharging";
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.beep ];
      script = ''
        bat=/sys/class/power_supply/${cfg.battery}
        while true; do
          capacity=$(cat "$bat/capacity" 2>/dev/null || echo 100)
          status=$(cat "$bat/status" 2>/dev/null || echo Unknown)
          if [ "$status" = Discharging ] && [ "$capacity" -lt ${toString cfg.threshold} ] && [ -e /dev/input/pcbeep ]; then
            beep -e /dev/input/pcbeep -f 2000 -l 150 -d 100 -r 3 || true
            sleep 10
          else
            sleep 30
          fi
        done
      '';
      serviceConfig.Restart = "always";
    };
  };
}
