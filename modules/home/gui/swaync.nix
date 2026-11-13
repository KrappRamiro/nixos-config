{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.swaync;
  swaync = config.services.swaync.package;
  client = "${swaync}/bin/swaync-client";

  # Notification sound. SwayNC runs scripts even in do-not-disturb and only
  # runs the first matching one, so a single script decides: no sound for
  # low urgency, and in DND only critical notifications make a sound.
  notifySound = pkgs.writeShellScript "swaync-sound" ''
    [ "''${SWAYNC_URGENCY:-Normal}" = Low ] && exit 0
    if [ "$(${client} --get-dnd 2>/dev/null)" = true ] && [ "''${SWAYNC_URGENCY:-}" != Critical ]; then
      exit 0
    fi
    exec ${pkgs.pipewire}/bin/pw-play ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/dialog-warning.oga
  '';

  # Toggles do-not-disturb and shows the new state (popup when the OSD is on).
  dndToggle = pkgs.writeShellApplication {
    name = "swaync-dnd-toggle";
    runtimeInputs = [ swaync ] ++ lib.optional config.osd.enable config.services.swayosd.package;
    text = ''
      if [ "$(swaync-client --toggle-dnd)" = true ]; then
        msg="No molestar: activado"; icon=notification-disabled-symbolic
      else
        msg="No molestar: desactivado"; icon=notification-active-symbolic
      fi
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
  options.swaync = {
    enable = lib.mkEnableOption "SwayNC: notification popups plus a notification center panel with history";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !config.mako.enable;
        message = "swaync and mako are both notification daemons; enable only one.";
      }
    ];

    home.packages = [ pkgs.libnotify ]; # notify-send, for testing

    services.swaync = {
      enable = true;
      settings = {
        "$schema" = "${swaync}/etc/xdg/swaync/configSchema.json";

        # Popups top center (in view on an ultrawide); the panel opens on the
        # left, next to waybar and its bell button, full height.
        positionX = "center";
        positionY = "top";
        control-center-positionX = "left";
        control-center-positionY = "top";
        control-center-margin-top = 8;
        control-center-margin-bottom = 8;
        control-center-margin-left = 8;
        control-center-width = 440;
        fit-to-screen = true;
        notification-window-width = 440;
        layer = "overlay";
        control-center-layer = "top";
        layer-shell-cover-screen = true; # click outside the panel closes it

        timeout = 6;
        timeout-low = 4;
        timeout-critical = 0; # stays until dismissed
        transition-time = 200;
        notification-grouping = true;
        relative-timestamps = true; # absolute ones are full ISO dates
        image-visibility = "when-available";
        keyboard-shortcuts = true;
        hide-on-clear = true;
        hide-on-action = true;
        text-empty = "Sin notificaciones";
        script-fail-notify = false;

        scripts.sound = {
          app-name = ".*";
          exec = "${notifySound}";
        };

        widgets = [
          "title"
          "dnd"
          "mpris"
          "notifications"
        ];
        widget-config = {
          title = {
            text = "Notificaciones";
            clear-all-button = true;
            button-text = "Limpiar";
          };
          dnd.text = "No molestar";
          mpris = {
            autohide = true;
            show-album-art = "always";
          };
          notifications.vexpand = true;
        };
      };

      # Default stylesheet plus a gruvbox palette on top of its variables.
      style = ''
        @import url("file://${swaync}/etc/xdg/swaync/style.css");

        :root {
          --cc-bg: #1d2021;
          --noti-border-color: #504945;
          --noti-bg: 40, 40, 40;
          --noti-bg-alpha: 1;
          --noti-bg-darker: #1d2021;
          --noti-bg-hover: #3c3836;
          --noti-bg-focus: #3c3836;
          --noti-close-bg: #3c3836;
          --noti-close-bg-hover: #504945;
          --text-color: #ebdbb2;
          --text-color-disabled: #a89984;
          --bg-selected: #fabd2f;
          --border-radius: 14px;
          --notification-icon-size: 48px;
          --font-size-body: 13px;
          --font-size-summary: 14px;
        }

        * {
          font-family: "JetBrainsMono Nerd Font Propo", sans-serif;
        }

        .control-center {
          border: 2px solid #504945;
          border-radius: 16px;
        }
        .notification-row .notification-background .notification.critical {
          border: 2px solid #fb4934;
        }
        /* Low urgency: dimmer text, never transparent (unreadable over a
           light page). Every popup stays fully opaque. */
        .notification-row .notification-background .notification.low .summary,
        .notification-row .notification-background .notification.low .body {
          color: #a89984;
        }
        .widget-title > label {
          font-weight: bold;
          color: #fabd2f;
        }
        .widget-title > button,
        .notification-row .notification-background .notification .notification-action > button {
          border-radius: 10px;
        }
        /* GTK's default focus ring is blue; keep it, but in the palette. */
        .notification-row:focus,
        .notification-group:focus {
          outline: 2px solid #504945;
          outline-offset: -2px;
          border-radius: 14px;
        }
        .widget-dnd switch:checked {
          background: #fabd2f;
        }
      '';
    };

    wayland.windowManager.sway.config.keybindings =
      let
        mod = config.wayland.windowManager.sway.config.modifier;
      in
      # mkOptionDefault, same as sway.nix: a plain definition would take
      # priority over sway.nix's bindings and replace all of them.
      lib.mkOptionDefault {
        "${mod}+n" = "exec ${client} --toggle-panel --skip-wait";
        "${mod}+Shift+n" = "exec ${client} --close-all";
        "${mod}+Alt+n" = "exec ${dndToggle}/bin/swaync-dnd-toggle";
      };
  };
}
