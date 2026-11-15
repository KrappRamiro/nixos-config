{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.nightLight;
  systemctl = "${pkgs.systemd}/bin/systemctl";

  # While the wlsunset service runs, the screen follows the sun: neutral by
  # day, warm after sunset. Stopping it puts the colors back to normal at
  # once. The waybar pill shows and toggles exactly that.
  status = pkgs.writeShellScript "night-light-status" ''
    if ${systemctl} --user is-active --quiet wlsunset.service; then
      printf '{"text":"%s","class":"on","tooltip":"Luz nocturna: automática (cálida de noche)"}\n' "󰖔"
    else
      printf '{"text":"%s","class":"off","tooltip":"Luz nocturna: apagada"}\n' "󰖨"
    fi
  '';

  toggle = pkgs.writeShellApplication {
    name = "night-light-toggle";
    runtimeInputs = lib.optional config.osd.enable config.services.swayosd.package;
    text = ''
      if ${systemctl} --user is-active --quiet wlsunset.service; then
        ${systemctl} --user stop wlsunset.service
        msg="Luz nocturna: apagada"; icon=weather-clear-symbolic
      else
        ${systemctl} --user start wlsunset.service
        msg="Luz nocturna: automática"; icon=weather-clear-night-symbolic
      fi
      # Refresh the pill now instead of at its next poll. --kill-whom=main:
      # without it the signal also goes to waybar's helper processes (the
      # notification and battery feeds) and terminates them.
      ${systemctl} --user kill --kill-whom=main --signal=SIGRTMIN+${toString cfg.waybarSignal} waybar.service 2>/dev/null || true
      ${
        if config.osd.enable then
          ''swayosd-client --custom-icon "$icon" --custom-message "$msg"''
        else
          ''echo "$msg"''
      }
    '';
  };
in
{
  options.nightLight = {
    enable = lib.mkEnableOption "night light: warmer screen colors after sunset (wlsunset), with a waybar pill to turn it off and on";

    latitude = lib.mkOption {
      type = lib.types.str;
      default = "-34.6"; # Buenos Aires
      description = "Latitude used to work out sunrise and sunset.";
    };
    longitude = lib.mkOption {
      type = lib.types.str;
      default = "-58.4"; # Buenos Aires
      description = "Longitude used to work out sunrise and sunset.";
    };
    nightTemperature = lib.mkOption {
      type = lib.types.int;
      default = 4000;
      description = "Color temperature at night, in Kelvin. Lower is warmer; daylight is 6500.";
    };

    waybarSignal = lib.mkOption {
      type = lib.types.int;
      readOnly = true;
      default = 9;
      description = "Real-time signal number the waybar pill listens on.";
    };
    statusCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${status}";
      description = "Command that prints the pill state as JSON. Used by waybar.";
    };
    toggleCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${toggle}/bin/night-light-toggle";
      description = "Command that turns the night light off or on. Used by waybar.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.wlsunset = {
      enable = true;
      inherit (cfg) latitude longitude;
      temperature = {
        day = 6500;
        night = cfg.nightTemperature;
      };
    };

    home.packages = [ toggle ];
  };
}
