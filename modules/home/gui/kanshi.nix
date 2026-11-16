{
  lib,
  config,
  ...
}:
{
  options.kanshi = {
    enable = lib.mkEnableOption "Enables kanshi, which turns the laptop panel off while an external monitor is connected";

    internalOutput = lib.mkOption {
      type = lib.types.str;
      default = "eDP-1";
      description = "Name of the built-in laptop panel, as shown by swaymsg -t get_outputs.";
    };
  };

  config = lib.mkIf config.kanshi.enable {
    services.kanshi = {
      enable = true;
      # kanshi picks the first profile whose outputs match exactly what is
      # connected, so "docked" only applies when the panel plus one other
      # monitor are present.
      settings = [
        # The Samsung ultrawide's preferred EDID mode is not always 5120x1440
        # (it can first report a different EDID on hotplug), so pin its mode.
        {
          profile = {
            name = "docked-samsung-ultrawide";
            outputs = [
              {
                criteria = config.kanshi.internalOutput;
                status = "disable";
              }
              {
                criteria = "Samsung Electric Company C49RG9x *";
                status = "enable";
                mode = "5120x1440@59.977Hz";
              }
            ];
          };
        }
        {
          profile = {
            name = "docked";
            outputs = [
              {
                criteria = config.kanshi.internalOutput;
                status = "disable";
              }
              {
                criteria = "*";
                status = "enable";
              }
            ];
          };
        }
        {
          profile = {
            name = "undocked";
            outputs = [
              {
                criteria = config.kanshi.internalOutput;
                status = "enable";
              }
            ];
          };
        }
      ];
    };

    # swaymsg reload resets every output to the sway config, which re-enables
    # the panel without a hotplug event, so kanshi has to re-apply its profile.
    wayland.windowManager.sway.config.startup = [
      {
        command = "${config.services.kanshi.package}/bin/kanshictl reload";
        always = true;
      }
    ];
  };
}
