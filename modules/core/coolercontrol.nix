{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.core.coolercontrol.enable = lib.mkEnableOption "CoolerControl, a GUI and daemon for controlling fan/pump curves via hwmon and liquidctl";

  config = lib.mkIf config.core.coolercontrol.enable {
    programs.coolercontrol.enable = true;

    # Fallback for hwmon chips CoolerControl's built-in Super-I/O detection
    # doesn't pick up automatically; run `sudo sensors-detect` to probe.
    environment.systemPackages = [ pkgs.lm_sensors ];
  };
}
