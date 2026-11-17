{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.swaync;
  p = config.theme.palette;
  swaync = config.services.swaync.package;
  client = "${swaync}/bin/swaync-client";

  # Apps whose notifications get top priority: raised to critical (see
  # notification-visibility), so their popups never time out. Each entry is
  # a swaync matcher: every field is an unanchored regex and all must match.
  # Firefox sends web notifications as app "Firefox" with no site origin, so
  # web apps are told apart by their summary text.
  priorityApps = {
    discord.app-name = "[Dd]iscord";
    slack-desktop.app-name = "^[Ss]lack$";
    slack-web = {
      app-name = "^Firefox$";
      summary = "^New (message|reply|mention)";
    };
    # Google Calendar reminders: summary is the event title, body its time
    # range, like "2:16pm – 2:31pm" (also fits 24-hour "14:16 – 14:31").
    google-calendar = {
      app-name = "^Firefox$";
      body = "^[0-9]{1,2}(:[0-9]{2})? ?([ap]m)? – [0-9]";
    };
  };

  # swaync matcher field -> env var swaync passes to scripts.
  envVar = {
    app-name = "SWAYNC_APP_NAME";
    summary = "SWAYNC_SUMMARY";
    body = "SWAYNC_BODY";
  };

  # Bash test for "this notification is from a priority app", same regexes
  # as swaync (unanchored, all fields must match). Uses the script's `m`
  # helper: a quoted regex after =~ would match literally.
  isPriority = lib.concatMapStringsSep " || " (
    rule:
    "{ "
    + lib.concatStringsSep " && " (
      lib.mapAttrsToList (field: re: "m \"\${${envVar.${field}}:-}\" ${lib.escapeShellArg re}") rule
    )
    + "; }"
  ) (lib.attrValues priorityApps);

  # Notification sound. SwayNC runs scripts even in do-not-disturb and only
  # runs the first matching one, so a single script decides: no sound for
  # low urgency, and in DND only critical notifications make a sound.
  # Priority apps are raised to critical only so their popups never time
  # out; in DND their popup is hidden right away and they make no sound, so
  # they still land silently in the panel. A script is needed because swaync
  # has no per-app timeout and always lets critical popups through DND
  # (hardcoded in notiDaemon.vala as of 0.12.6).
  notifySound = pkgs.writeShellScript "swaync-sound" ''
    m() { [[ $1 =~ $2 ]]; }
    [ "''${SWAYNC_URGENCY:-Normal}" = Low ] && exit 0
    if [ "$(${client} --get-dnd 2>/dev/null)" = true ]; then
      if ${isPriority}; then exec ${client} --hide-latest; fi
      [ "''${SWAYNC_URGENCY:-}" != Critical ] && exit 0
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
        notification-window-width = 640;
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

        # Priority apps (see priorityApps): raised to critical, so their
        # popups stay until dismissed (timeout-critical = 0). The sound
        # script hides them in DND.
        notification-visibility = lib.mapAttrs (
          _: rule:
          rule
          // {
            state = "enabled";
            override-urgency = "critical";
          }
        ) priorityApps;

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
            # playerctld re-exports the active player under its own MPRIS
            # name, so without this every track shows up twice.
            blacklist = [ "playerctld" ];
          };
          notifications.vexpand = true;
        };
      };

      # Default stylesheet plus a gruvbox palette on top of its variables.
      style = ''
        @import url("file://${swaync}/etc/xdg/swaync/style.css");

        :root {
          --cc-bg: ${p.base};
          --noti-border-color: ${p.border};
          --noti-bg: 40, 40, 40;
          --noti-bg-alpha: 1;
          --noti-bg-darker: ${p.base};
          --noti-bg-hover: ${p.hover};
          --noti-bg-focus: ${p.hover};
          --noti-close-bg: ${p.hover};
          --noti-close-bg-hover: ${p.border};
          --text-color: ${p.text};
          --text-color-disabled: ${p.dim};
          --bg-selected: ${p.yellow};
          --border-radius: 14px;
          --notification-icon-size: 48px;
          --font-size-body: 16px;
          --font-size-summary: 18px;
        }

        * {
          font-family: "JetBrainsMono Nerd Font Propo", sans-serif;
        }

        .control-center {
          border: 2px solid ${p.border};
          border-radius: 16px;
        }
        .notification-row .notification-background .notification.critical {
          border: 2px solid ${p.red};
        }
        /* Low urgency: dimmer text, never transparent (unreadable over a
           light page). Every popup stays fully opaque. */
        .notification-row .notification-background .notification.low .summary,
        .notification-row .notification-background .notification.low .body {
          color: ${p.dim};
        }
        /* The default 4px margin leaves the image touching the text. */
        .notification-row .notification-background .notification .notification-default-action .notification-content .image {
          margin-right: 14px;
        }
        /* Square cover for the osd-media track popups. swaync (0.12.6) only
           exposes the urgency as a CSS class, not the app or category, and
           those popups are low urgency: so every low notification with an
           image gets a square one. */
        .notification-row .notification-background .notification.low .notification-default-action .notification-content .image {
          border-radius: 4px;
        }
        .widget-title > label {
          font-weight: bold;
          color: ${p.yellow};
        }
        .widget-title > button,
        .notification-row .notification-background .notification .notification-action > button {
          border-radius: 10px;
        }
        /* GTK's default focus ring is blue; keep it, but in the palette. */
        .notification-row:focus,
        .notification-group:focus {
          outline: 2px solid ${p.border};
          outline-offset: -2px;
          border-radius: 14px;
        }
        .widget-dnd switch:checked {
          background: ${p.yellow};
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
