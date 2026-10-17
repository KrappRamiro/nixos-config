{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.waybar;

  # Small rofi-based power menu (replaces the full-screen wlogout overlay).
  # Positioned at the left edge of the screen, next to the waybar power button.
  powerMenu = pkgs.writeShellApplication {
    name = "power-menu";
    runtimeInputs = with pkgs; [
      rofi
      swaylock
      sway
      systemd
    ];
    text = ''
      THEME='
      * {
        bg:        #1d2021;
        bg-alt:    #282828;
        fg:        #ebdbb2;
        red:       #fb4934;
        font:      "JetBrainsMono Nerd Font Mono 11";
        background-color: transparent;
        text-color: @fg;
      }
      window {
        background-color: @bg;
        border: 2px solid;
        border-color: @red;
        border-radius: 12px;
        padding: 10px;
        width: 200px;
        location: west;
        anchor: west;
        x-offset: 50px;
      }
      inputbar {
        background-color: @bg-alt;
        border-radius: 8px;
        padding: 8px 12px;
        spacing: 8px;
        margin: 0 0 8px 0;
      }
      prompt { text-color: @red; }
      entry { placeholder: ""; }
      listview { spacing: 4px; }
      element { padding: 8px 12px; border-radius: 6px; }
      element selected { background-color: @red; text-color: @bg; }
      element-text { text-color: inherit; }
      '

      selected=$(printf '%s\n' Lock Logout Suspend Reboot Shutdown \
        | rofi -dmenu -i -p Power -theme-str "$THEME" -no-config)

      case "$selected" in
        Lock)     exec swaylock ;;
        Logout)   exec swaymsg exit ;;
        Suspend)  exec systemctl suspend ;;
        Reboot)   exec systemctl reboot ;;
        Shutdown) exec systemctl poweroff ;;
      esac
    '';
  };
in
{
  options.waybar = {
    enable = lib.mkEnableOption "Enables Waybar status bar";
    battery.enable = lib.mkEnableOption "Show battery profile module (laptops only)";
  };

  config = lib.mkIf cfg.enable {
    # ============================================================
    # Companion GUI apps invoked from waybar on-click handlers
    # ============================================================
    home.packages = with pkgs; [
      pwvucontrol # audio mixer (pipewire-native, GTK4)
      overskride # bluetooth manager (modern, GTK4)
      networkmanagerapplet # provides nm-connection-editor (no autostart applet)
    ];

    programs.waybar = {
      enable = true;

      # ============================================================
      # JSON CONFIG — vertical bar, gruvbox dark, pill-grouped modules
      # ============================================================
      settings = [
        (
          {
            layer = "top";
            position = "left";
            width = 44;
            spacing = 0;
            margin-top = 6;
            margin-bottom = 6;
            margin-left = 4;

            modules-left = [ "sway/workspaces" ];
            modules-center = [ "clock" ];
            modules-right = [
              "group/system"
            ]
            ++ lib.optional cfg.battery.enable "custom/battery-profile"
            ++ [
              "tray"
              "custom/power"
            ];

            "sway/workspaces" = {
              disable-scroll = true;
              all-outputs = true;
              format = "{index}";
            };

            # ---------- Group: network + audio + bluetooth ----------
            "group/system" = {
              orientation = "vertical";
              modules = [
                "network"
                "wireplumber"
                "bluetooth"
              ];
            };

            network = {
              format = "";
              format-wifi = "";
              format-ethernet = "";
              format-linked = "";
              format-disconnected = "";
              tooltip-format = "{ifname} via {gwaddr}";
              tooltip-format-wifi = "  {essid} ({signalStrength}%)\n {ipaddr}\n {bandwidthDownBytes}  {bandwidthUpBytes}";
              tooltip-format-ethernet = "  {ifname}\n {ipaddr}";
              tooltip-format-disconnected = "Disconnected";
              interval = 5;
              on-click = "${pkgs.networkmanagerapplet}/bin/nm-connection-editor";
            };

            wireplumber = {
              format = "{icon}";
              format-muted = "";
              format-icons = [
                ""
                ""
                ""
              ];
              tooltip-format = "{volume}%";
              on-click = "${pkgs.pwvucontrol}/bin/pwvucontrol";
              on-click-right = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
              on-scroll-up = "wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+";
              on-scroll-down = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
              scroll-step = 5;
            };

            bluetooth = {
              format = "";
              format-disabled = "";
              format-off = "";
              format-on = "";
              format-connected = "";
              format-connected-battery = "";
              tooltip-format = "{controller_alias}\t{controller_address}";
              tooltip-format-connected = "{controller_alias}\n\n{num_connections} connected\n{device_enumerate}";
              tooltip-format-enumerate-connected = "{device_alias}\t{device_address}";
              tooltip-format-enumerate-connected-battery = "{device_alias}\t{device_battery_percentage}%";
              on-click = "${pkgs.overskride}/bin/overskride";
            };

            tray = {
              icon-size = 16;
              spacing = 6;
            };

            "custom/power" = {
              format = "";
              on-click = "${powerMenu}/bin/power-menu";
              tooltip = false;
            };

            clock = {
              format = "{:%H\n%M}";
              tooltip-format = "<big>{:%Y %B}</big>\n<tt><small>{calendar}</small></tt>";
              calendar = {
                mode = "month";
                mode-mon-col = 3;
                weeks-pos = "right";
                on-scroll = 1;
                format = {
                  months = "<span color='#fabd2f'><b>{}</b></span>";
                  days = "<span color='#ebdbb2'><b>{}</b></span>";
                  weeks = "<span color='#83a598'><b>W{}</b></span>";
                  weekdays = "<span color='#fe8019'><b>{}</b></span>";
                  today = "<span color='#fb4934'><b><u>{}</u></b></span>";
                };
              };
            };
          }
          // lib.optionalAttrs cfg.battery.enable {
            "custom/battery-profile" = {
              exec = pkgs.writeShellScript "battery-profile" ''
                capacity=$(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null || echo "?")
                start=$(cat /sys/class/power_supply/BAT0/charge_start_threshold 2>/dev/null || echo "?")
                stop=$(cat /sys/class/power_supply/BAT0/charge_stop_threshold 2>/dev/null || echo "?")
                behaviour=$(cat /sys/class/power_supply/BAT0/charge_behaviour 2>/dev/null | grep -oP '\[\K[^\]]+' || echo "?")
                status=$(cat /sys/class/power_supply/BAT0/status 2>/dev/null || echo "?")
                ac=$(cat /sys/class/power_supply/AC/online 2>/dev/null || echo "?")

                if [ "''${ac}" = "1" ]; then
                  icon=""
                elif [ "''${capacity}" -ge 80 ] 2>/dev/null; then icon=""
                elif [ "''${capacity}" -ge 60 ] 2>/dev/null; then icon=""
                elif [ "''${capacity}" -ge 40 ] 2>/dev/null; then icon=""
                elif [ "''${capacity}" -ge 20 ] 2>/dev/null; then icon=""
                else icon=""
                fi

                class="ok"
                if [ "''${capacity}" -le 15 ] 2>/dev/null; then class="critical"
                elif [ "''${capacity}" -le 30 ] 2>/dev/null; then class="warning"
                fi

                if [ "''${behaviour}" = "inhibit-charge" ]; then
                  profile="AC-only"
                else
                  profile="''${start}-''${stop}%"
                fi

                if [ "''${ac}" = "1" ]; then
                  charger="connected"
                else
                  charger="not connected"
                fi

                text="$(printf '%s\n%s' "''${icon}" "''${capacity}")"
                tooltip="Battery: ''${capacity}% — ''${status}\nProfile: ''${profile}\nCharger: ''${charger}"

                ${pkgs.jq}/bin/jq -nc \
                  --arg text "''${text}" \
                  --arg tooltip "''${tooltip}" \
                  --arg class "''${class}" \
                  '{text: $text, tooltip: $tooltip, class: $class}'
              '';
              return-type = "json";
              interval = 30;
            };
          }
        )
      ];

      # ============================================================
      # CSS — gruvbox dark, pill containers (border-radius 14px)
      # ============================================================
      style = ''
        /* ---- Gruvbox Dark palette ----
           bg0_h: #1d2021   bg0:   #282828   bg1: #3c3836
           bg2:   #504945   bg3:   #665c54   bg4: #7c6f64
           fg0:   #fbf1c7   fg1:   #ebdbb2   fg4: #a89984
           red:   #fb4934   green: #b8bb26   yellow: #fabd2f
           blue:  #83a598   purple:#d3869b   aqua: #8ec07c
           orange:#fe8019                                   */

        * {
          font-family: "JetBrainsMono Nerd Font", "Symbols Nerd Font Mono", "Symbols Nerd Font", monospace;
          font-size: 14px;
          border: none;
          border-radius: 0;
          min-width: 0;
          min-height: 0;
        }

        window#waybar {
          background-color: #1d2021;
          color: #ebdbb2;
        }

        /* ---- Workspaces pill ---- */
        #workspaces {
          background-color: #282828;
          border-radius: 14px;
          margin: 6px 4px;
          padding: 4px 0;
        }

        #workspaces button {
          all: unset;
          margin: 3px 4px;
          padding: 4px 0;
          min-width: 24px;
          border-radius: 10px;
          color: #a89984;
          font-size: 12px;
          font-weight: bold;
          transition: background-color 0.2s ease, color 0.2s ease;
        }

        #workspaces button:hover {
          background-color: #504945;
          color: #ebdbb2;
        }

        #workspaces button.focused {
          background-color: #fabd2f;
          color: #1d2021;
        }

        #workspaces button.urgent {
          background-color: #fb4934;
          color: #1d2021;
          animation: blink-urgent 0.9s linear infinite alternate;
        }

        @keyframes blink-urgent {
          to { background-color: #cc241d; }
        }

        /* ---- Pills (each is its own container) ---- */
        #group-system,
        #custom-battery-profile,
        #tray,
        #custom-power,
        #clock {
          background-color: #282828;
          border-radius: 14px;
          margin: 6px 4px;
          padding: 8px 0;
          min-width: 28px;
          transition: background-color 0.2s ease, color 0.2s ease;
        }

        /* ---- Modules inside the system pill (no individual bg) ---- */
        #group-system #network,
        #group-system #wireplumber,
        #group-system #bluetooth {
          background-color: transparent;
          padding: 4px 0;
          margin: 0;
        }

        /* ---- Individual module colors ---- */
        #network {
          color: #83a598;
        }
        #network.disconnected {
          color: #fb4934;
        }
        #network:hover {
          color: #b8bb26;
        }

        #wireplumber {
          color: #d3869b;
        }
        #wireplumber.muted {
          color: #665c54;
        }

        #bluetooth {
          color: #8ec07c;
        }
        #bluetooth.disabled,
        #bluetooth.off {
          color: #665c54;
        }
        #bluetooth.connected {
          color: #fabd2f;
        }

        /* ---- Battery (own pill) ---- */
        #custom-battery-profile {
          color: #b8bb26;
          font-size: 11px;
          font-weight: bold;
        }
        #custom-battery-profile.warning {
          color: #fe8019;
        }
        #custom-battery-profile.critical {
          color: #fb4934;
          animation: blink-critical 0.8s linear infinite alternate;
        }

        @keyframes blink-critical {
          to { color: #cc241d; }
        }

        /* ---- Tray ---- */
        #tray {
          padding: 6px 0;
        }
        #tray > .passive {
          -gtk-icon-effect: dim;
        }
        #tray > .needs-attention {
          -gtk-icon-effect: highlight;
          color: #fb4934;
        }
        #tray > .active {
          -gtk-icon-effect: none;
        }

        /* ---- Power button (red accent) ---- */
        #custom-power {
          color: #fb4934;
          font-size: 16px;
          padding: 12px 0;
          min-width: 30px;
        }
        #custom-power label {
          padding-left: 1px;
        }
        #custom-power:hover {
          background-color: #fb4934;
          color: #1d2021;
        }

        /* ---- Clock (green accent, stacked HH/MM) ---- */
        #clock {
          color: #b8bb26;
          font-size: 12px;
          font-weight: bold;
          padding: 8px 2px;
          margin-bottom: 6px;
        }
      '';
    };
  };
}
