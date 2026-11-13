{
  pkgs,
  lib,
  config,
  ...
}:
let
  sound =
    name:
    "exec ${pkgs.pipewire}/bin/pw-play ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/${name}.oga";

  # Toggles do-not-disturb and shows the new state, as a popup when the OSD
  # is enabled, else as a low-urgency notification (visible only when turning
  # DND off, since DND hides it).
  dndToggle = pkgs.writeShellApplication {
    name = "mako-dnd-toggle";
    runtimeInputs = [
      pkgs.mako
      pkgs.libnotify
    ]
    ++ lib.optional config.osd.enable config.services.swayosd.package;
    text = ''
      makoctl mode -t do-not-disturb >/dev/null
      if makoctl mode | grep -qx do-not-disturb; then
        msg="No molestar: activado"; icon=notification-disabled-symbolic
      else
        msg="No molestar: desactivado"; icon=notification-active-symbolic
      fi
      ${
        if config.osd.enable then
          ''swayosd-client --custom-icon "$icon" --custom-message "$msg"''
        else
          ''notify-send -u low -i "$icon" "$msg"''
      }
    '';
  };
in
{
  options = {
    mako.enable = lib.mkEnableOption "Enables Mako, notifications service";
  };

  config = lib.mkIf config.mako.enable {
    services.mako = {
      enable = true;
      settings = {
        # Gruvbox dark, matching waybar. Top center, like GNOME, so it stays
        # in view on an ultrawide screen.
        anchor = "top-center";
        layer = "overlay";
        font = "JetBrainsMono Nerd Font 11";
        width = 420;
        height = 160;
        margin = "12";
        padding = "14,16";
        outer-margin = "8";
        border-size = 2;
        border-radius = 14;
        background-color = "#1d2021f0";
        text-color = "#ebdbb2";
        border-color = "#504945";
        progress-color = "over #fabd2f55";
        icons = true;
        max-icon-size = 48;
        icon-location = "left";
        markup = true;
        actions = true;
        format = "<b>%s</b>\\n%b";
        max-visible = 4;
        sort = "-time";
        # Only merge repeats of the same notification; a counter shows how many.
        group-by = "app-name,summary";
        default-timeout = 6000;
        ignore-timeout = false;
        history = true;
        max-history = 20;

        on-notify = sound "dialog-warning";
        on-button-left = "invoke-default-action";
        on-button-middle = "dismiss-group";
        on-button-right = "dismiss";

        "urgency=low" = {
          border-color = "#3c3836";
          text-color = "#a89984";
          default-timeout = 4000;
          on-notify = "none";
        };
        "urgency=critical" = {
          border-color = "#fb4934";
          default-timeout = 0; # stays until dismissed
        };
        # Grouped notifications show a counter instead of stacking.
        grouped = {
          format = "<b>%s</b> <span color='#a89984'>(%g)</span>\\n%b";
        };
        # Do not disturb: hide everything except critical, no sound.
        "mode=do-not-disturb" = {
          invisible = 1;
          on-notify = "none";
        };
        "mode=do-not-disturb urgency=critical" = {
          invisible = 0;
        };
      };
    };
    home.packages = [
      pkgs.libnotify # notify-send, for testing
      dndToggle
    ];

    # mkOptionDefault, same as sway.nix: a plain definition would take
    # priority over sway.nix's bindings and replace all of them.
    wayland.windowManager.sway.config.keybindings =
      let
        mod = config.wayland.windowManager.sway.config.modifier;
      in
      lib.mkOptionDefault {
        "${mod}+n" = "exec makoctl dismiss";
        "${mod}+Shift+n" = "exec makoctl dismiss --all";
        "${mod}+Ctrl+n" = "exec makoctl restore";
        "${mod}+Alt+n" = "exec ${dndToggle}/bin/mako-dnd-toggle";
      };
  };
}
