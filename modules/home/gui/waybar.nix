{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.waybar;

  # Toggle a GUI helper: if a process matching the given binary path is
  # already running, kill it; otherwise launch it. Lets each waybar pill
  # double as an open/close button for its popover window.
  toggleApp = appPath: pkgs.writeShellApplication {
    name = "toggle-${baseNameOf appPath}";
    runtimeInputs = [pkgs.procps];
    text = ''
      if pgrep -f "${appPath}" > /dev/null; then
        pkill -f "${appPath}" || true
      else
        exec "${appPath}"
      fi
    '';
  };

  pwvucontrolToggle = toggleApp "${pkgs.pwvucontrol}/bin/pwvucontrol";
  overskrideToggle = toggleApp "${pkgs.overskride}/bin/overskride";
  nmConnEditorToggle = toggleApp "${pkgs.networkmanagerapplet}/bin/nm-connection-editor";

  # Small rofi-based power menu — toggles itself on repeated waybar clicks.
  powerMenu = pkgs.writeShellApplication {
    name = "power-menu";
    runtimeInputs = with pkgs; [rofi swaylock sway systemd procps];
    text = ''
      # Toggle: if our rofi power menu is up, dismiss it.
      if pgrep -f 'rofi -dmenu -i -p Power' > /dev/null; then
        pkill -f 'rofi -dmenu -i -p Power' || true
        exit 0
      fi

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
        location: south west;
        anchor: south west;
        x-offset: 50px;
        y-offset: -20px;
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
in {
  options.waybar = {
    enable = lib.mkEnableOption "Enables Waybar status bar";
    battery.enable = lib.mkEnableOption "Show battery profile module (laptops only)";
  };

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      pwvucontrol # audio mixer (pipewire-native, GTK4)
      overskride # bluetooth manager (modern, GTK4)
      networkmanagerapplet # provides nm-connection-editor
    ];

    programs.waybar = {
      enable = true;

      # ============================================================
      # Layout — vertical, three pills (top/middle/bottom).
      # Inspired by Pipshag/dotfiles_kitties, recolored to gruvbox dark.
      # ============================================================
      settings = [
        ({
            layer = "top";
            position = "left";
            width = 36;
            spacing = 2;
            margin-top = 4;
            margin-bottom = 4;
            margin-left = 4;

            modules-left = ["clock" "tray"];
            modules-center = ["sway/workspaces"];
            modules-right =
              ["network" "wireplumber" "bluetooth"]
              ++ lib.optional cfg.battery.enable "custom/battery-profile"
              ++ ["custom/power"];

            "sway/workspaces" = {
              disable-scroll = true;
              all-outputs = true;
              format = "{index}";
            };

            clock = {
              tooltip = true;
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

            tray = {
              icon-size = 16;
              spacing = 6;
              show-passive-items = true;
            };

            network = {
              format = "";
              format-wifi = "";
              format-ethernet = "";
              format-linked = "";
              format-disconnected = "";
              tooltip-format = "{ifname} via {gwaddr}";
              tooltip-format-wifi = "  {essid} ({signalStrength}%)\n {ipaddr}";
              tooltip-format-ethernet = "{ifname}\n {ipaddr}";
              tooltip-format-disconnected = "Disconnected";
              interval = 5;
              on-click = "${nmConnEditorToggle}/bin/toggle-nm-connection-editor";
            };

            wireplumber = {
              format = "{icon}";
              format-muted = "";
              format-icons = ["" "" ""];
              tooltip-format = "{volume}%";
              on-click = "${pwvucontrolToggle}/bin/toggle-pwvucontrol";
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
              tooltip-format = "{controller_alias}";
              tooltip-format-connected = "{controller_alias}\n{num_connections} connected\n{device_enumerate}";
              tooltip-format-enumerate-connected = "{device_alias}";
              on-click = "${overskrideToggle}/bin/toggle-overskride";
            };

            "custom/power" = {
              format = "";
              on-click = "${powerMenu}/bin/power-menu";
              tooltip = false;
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
                power_now=$(cat /sys/class/power_supply/BAT0/power_now 2>/dev/null || echo "0")
                energy_now=$(cat /sys/class/power_supply/BAT0/energy_now 2>/dev/null || echo "0")
                energy_full=$(cat /sys/class/power_supply/BAT0/energy_full 2>/dev/null || echo "0")

                # Mains supply isn't always named "AC" (e.g. "ADP1" on some
                # Lenovo boards), so find whichever power_supply reports
                # type "Mains" instead of hardcoding the device name.
                ac="0"
                for mains_type in /sys/class/power_supply/*/type; do
                  if [ "$(cat "''${mains_type}" 2>/dev/null)" = "Mains" ]; then
                    ac=$(cat "''${mains_type%/type}/online" 2>/dev/null || echo "0")
                    break
                  fi
                done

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
                elif [ "''${start}" = "?" ] && [ "''${stop}" = "?" ]; then
                  # No charge-threshold sysfs on this hardware (e.g. plain
                  # ACPI battery instead of thinkpad_acpi) — omit the line
                  # instead of showing a meaningless "?-?%".
                  profile=""
                else
                  profile="''${start}-''${stop}%"
                fi

                if [ "''${ac}" = "1" ]; then
                  charger="connected"
                else
                  charger="not connected"
                fi

                # power_now/energy_now/energy_full are in µW/µWh, so
                # energy_now / power_now already comes out in hours —
                # awk does the division since bash has no floats.
                watts=""
                time_est=""
                energy_now_wh=""
                energy_full_wh=""
                if [ "''${power_now}" -gt 0 ] 2>/dev/null; then
                  watts=$(${pkgs.gawk}/bin/awk -v p="''${power_now}" 'BEGIN { printf "%.1f", p / 1000000 }')

                  if [ "''${status}" = "Discharging" ] && [ "''${energy_now}" -gt 0 ] 2>/dev/null; then
                    time_est=$(${pkgs.gawk}/bin/awk -v e="''${energy_now}" -v p="''${power_now}" \
                      'BEGIN { m = int(e / p * 60); printf "Time left: %dh %02dm", int(m / 60), m % 60 }')
                  elif [ "''${status}" = "Charging" ] && [ "''${energy_full}" -gt 0 ] 2>/dev/null; then
                    time_est=$(${pkgs.gawk}/bin/awk -v e="''${energy_now}" -v f="''${energy_full}" -v p="''${power_now}" \
                      'BEGIN { m = int((f - e) / p * 60); printf "Time to full: %dh %02dm", int(m / 60), m % 60 }')
                  fi
                fi

                # energy_now/energy_full are capacity (Wh), not a rate —
                # distinct from power_now (W), which is the draw/charge
                # rate shown separately as "Power Draw" below.
                if [ "''${energy_full}" -gt 0 ] 2>/dev/null; then
                  energy_now_wh=$(${pkgs.gawk}/bin/awk -v e="''${energy_now}" 'BEGIN { printf "%.1f", e / 1000000 }')
                  energy_full_wh=$(${pkgs.gawk}/bin/awk -v f="''${energy_full}" 'BEGIN { printf "%.1f", f / 1000000 }')
                fi

                # printf interprets \n in its format string into a real
                # newline; plain string interpolation doesn't (neither Nix
                # nor bash double quotes treat \n as an escape here) — it
                # used to land as literal backslash-n text in the tooltip.
                if [ -n "''${energy_full_wh}" ]; then
                  tooltip=$(printf 'Battery: %s%% (%s Wh / %s Wh) — %s' \
                    "''${capacity}" "''${energy_now_wh}" "''${energy_full_wh}" "''${status}")
                else
                  tooltip=$(printf 'Battery: %s%% — %s' "''${capacity}" "''${status}")
                fi

                if [ -n "''${profile}" ]; then
                  tooltip=$(printf '%s\nProfile: %s' "''${tooltip}" "''${profile}")
                fi

                tooltip=$(printf '%s\nCharger: %s' "''${tooltip}" "''${charger}")

                if [ -n "''${watts}" ]; then
                  tooltip=$(printf '%s\nPower Draw: %s W' "''${tooltip}" "''${watts}")
                fi
                if [ -n "''${time_est}" ]; then
                  tooltip=$(printf '%s\n%s' "''${tooltip}" "''${time_est}")
                fi

                ${pkgs.jq}/bin/jq -nc \
                  --arg text "''${icon}" \
                  --arg tooltip "''${tooltip}" \
                  --arg class "''${class}" \
                  '{text: $text, tooltip: $tooltip, class: $class}'
              '';
              return-type = "json";
              interval = 30;
            };
          })
      ];

      # ============================================================
      # CSS — gruvbox dark, three pill containers (top/center/bottom)
      # ============================================================
      style = ''
        /* ============================================================
           Gruvbox Dark + Zilero232 styling pattern adapted to vertical.
           Reference: https://github.com/Zilero232/arch-install-kit
           ============================================================
           Palette
           bg0_h:#1d2021  bg0:#282828  bg1:#3c3836  bg2:#504945  bg3:#665c54
           fg1:#ebdbb2    fg4:#a89984
           red:#fb4934    green:#b8bb26   yellow:#fabd2f   orange:#fe8019
           blue:#83a598   purple:#d3869b  aqua:#8ec07c                    */

        @define-color base    #1d2021;
        @define-color surface #282828;
        @define-color border  #3c3836;
        @define-color muted   #665c54;
        @define-color text    #ebdbb2;

        @define-color red     #fb4934;
        @define-color green   #b8bb26;
        @define-color yellow  #fabd2f;
        @define-color orange  #fe8019;
        @define-color blue    #83a598;
        @define-color purple  #d3869b;
        @define-color aqua    #8ec07c;

        * {
          border: none;
          border-radius: 0;
          font-family: "JetBrainsMono Nerd Font Mono", "Symbols Nerd Font Mono", "Symbols Nerd Font", monospace;
          font-size: 14px;
          font-weight: 600;
          min-height: 0;
          padding: 0;
          margin: 0;
        }

        window#waybar {
          background: rgba(15, 15, 20, 0.4);
          color: @text;
        }

        tooltip {
          background: @base;
          color: @text;
          border: 1px solid @border;
          border-radius: 8px;
          padding: 6px 10px;
        }
        tooltip label { color: @text; font-size: 12px; }

        /* ---- Workspaces (own container with bordered buttons) ---- */
        #workspaces {
          background: @base;
          padding: 4px;
          margin: 6px 4px;
          border-radius: 12px;
          border: 1px solid @border;
        }
        #workspaces button {
          padding: 4px 0;
          margin: 2px 0;
          background: @base;
          color: @muted;
          border-radius: 8px;
          border: 1px solid @border;
          font-weight: bold;
          min-width: 22px;
          transition: all 0.2s ease;
        }
        #workspaces button:hover {
          background: #3c3836;
          color: @text;
          border-color: @blue;
        }
        #workspaces button.focused {
          background: @yellow;
          color: @base;
          border-color: @orange;
        }
        #workspaces button.urgent {
          background: @red;
          color: @base;
          border-color: @red;
        }
        #workspaces button.empty { opacity: 0.3; }

        /* ---- Clock (top accent — solid background like Zilero) ---- */
        #clock {
          background: @aqua;
          color: @base;
          font-weight: bold;
          margin: 6px 4px;
          padding: 8px 0;
          border-radius: 12px;
          font-size: 13px;
        }

        /* ---- Each system module = its own pill, accent via top border ---- */
        #network,
        #wireplumber,
        #bluetooth,
        #custom-battery-profile {
          background: @surface;
          margin: 4px 4px;
          padding: 8px 0;
          border-radius: 12px;
          border-top: 3px solid;
          transition: all 0.2s ease;
        }

        #network            { color: @green;  border-top-color: @green; }
        #network.disconnected { color: @red; border-top-color: @red; }

        /* Bigger icon than the others, but compensate with less padding so
           the pill stays the same total height. */
        #wireplumber        { color: @yellow; border-top-color: @yellow; font-size: 20px; padding: 2px 0; }
        #wireplumber.muted  { color: @muted;  border-top-color: @muted; font-size: 20px; padding: 2px 0; }

        #bluetooth          { color: @blue;   border-top-color: @blue; }
        #bluetooth.off,
        #bluetooth.disabled { color: @muted;  border-top-color: @muted; }

        #custom-battery-profile          { color: @green;  border-top-color: @green; font-size: 12px; }
        #custom-battery-profile.warning  { color: @orange; border-top-color: @orange; }
        #custom-battery-profile.critical { color: @red;    border-top-color: @red; }

        /* hover dim */
        #network:hover, #wireplumber:hover, #bluetooth:hover,
        #custom-battery-profile:hover { opacity: 0.85; }

        /* ---- Tray (own pill, bordered) ---- */
        #tray {
          background: @surface;
          padding: 4px 0;
          margin: 4px 4px;
          border-radius: 12px;
          border: 1px solid @border;
        }
        #tray > .passive { opacity: 0.6; }
        #tray > .needs-attention {
          background-color: @red;
          color: @base;
          border-radius: 6px;
        }

        /* ---- Power (bottom accent — solid red like Zilero launcher) ---- */
        #custom-power {
          background: @red;
          color: @base;
          font-size: 16px;
          margin: 6px 4px;
          padding: 10px 0;
          border-radius: 12px;
          border: 2px solid @red;
          transition: all 0.2s ease;
        }
        #custom-power:hover {
          background: @base;
          color: @red;
        }
      '';
    };
  };
}
