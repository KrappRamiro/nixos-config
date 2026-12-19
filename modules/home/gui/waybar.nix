{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.waybar;
  p = config.theme.palette;

  # Toggle a GUI helper: if a process matching the given binary path is
  # already running, kill it; otherwise launch it. Lets a waybar pill double
  # as an open/close button for its window.
  toggleApp =
    appPath:
    pkgs.writeShellApplication {
      name = "toggle-${baseNameOf appPath}";
      runtimeInputs = [ pkgs.procps ];
      text = ''
        if pgrep -f "${appPath}" > /dev/null; then
          pkill -f "${appPath}" || true
        else
          exec "${appPath}"
        fi
      '';
    };

  pwvucontrolToggle = toggleApp "${pkgs.pwvucontrol}/bin/pwvucontrol";
  # Overskride saves the adapter it used (for example hci0) in dconf and on the next start asks BlueZ for that exact name.
  # It never falls back: if the adapter now has another index, it shows "An Error Occurred: this usually happens when the bluetooth service is disabled".
  # The index changes when the kernel registers the USB adapter again while the old one is still held, as after resuming from hibernation (hci0 became hci1).
  # This wrapper clears the saved name when /sys/class/bluetooth has no such adapter, so Overskride picks the current one.
  # It keeps argv[0] so the toggle below can still find the running window with pgrep.
  overskrideLauncher = pkgs.writeShellApplication {
    name = "overskride";
    runtimeInputs = [ pkgs.dconf ];
    text = ''
      key=/io/github/kaii_lb/Overskride
      saved=$(dconf read "$key/current-adapter-name" || true)
      saved=''${saved//\'/}
      if [ -n "$saved" ] && [ ! -e "/sys/class/bluetooth/$saved" ]; then
        dconf reset "$key/current-adapter-name"
        dconf reset "$key/original-adapter-name"
      fi
      exec -a "$0" ${pkgs.overskride}/bin/overskride "$@"
    '';
  };
  # The real package (desktop file, icons, schemas) with bin/overskride replaced by the launcher, so rofi and the waybar pill both go through it.
  overskride = pkgs.symlinkJoin {
    name = "overskride-${pkgs.overskride.version}";
    paths = [ pkgs.overskride ];
    postBuild = ''
      rm "$out/bin/overskride"
      ln -s ${overskrideLauncher}/bin/overskride "$out/bin/overskride"
    '';
  };
  overskrideToggle = toggleApp "${overskride}/bin/overskride";

  # Asks before logout/reboot/shutdown, the same way sway's exit binding does.
  confirm =
    label: cmd:
    "${pkgs.sway}/bin/swaynag -t warning -m '${label}?' -b 'Sí, ${lib.toLower label}' '${cmd}'";

  # Battery pill. Same information the old 30 s poller showed (charge, Wh,
  # status, charge profile, charger, power draw, time estimate) plus health,
  # but driven by power_supply uevents: plugging or unplugging the charger
  # shows up at once, and a 15 s tick keeps the percentage fresh.
  batteryStatus = pkgs.writeShellApplication {
    name = "waybar-battery";
    runtimeInputs = with pkgs; [
      systemd # udevadm
      gawk
      gnugrep
      jq
    ];
    text = ''
      bat=
      for d in /sys/class/power_supply/BAT*; do [ -e "$d" ] && bat=$d && break; done
      [ -n "$bat" ] || exit 0
      val() { local v; read -r v < "$bat/$1" 2>/dev/null && echo "$v" || echo "$2"; }
      wh() { awk -v x="$1" 'BEGIN { printf "%.1f", x / 1000000 }'; }

      build() {
        capacity=$(val capacity 0)
        status=$(val status Unknown)
        power_now=$(val power_now 0)
        energy_now=$(val energy_now 0)
        energy_full=$(val energy_full 0)
        energy_design=$(val energy_full_design 0)
        start=$(val charge_start_threshold "")
        stop=$(val charge_stop_threshold "")
        behaviour=$(grep -oP '\[\K[^\]]+' "$bat/charge_behaviour" 2>/dev/null || echo auto)

        # The mains supply is not always called AC (ADP1 on some Lenovos).
        ac=0
        for t in /sys/class/power_supply/*/type; do
          if [ "$(cat "$t" 2>/dev/null)" = Mains ]; then
            ac=$(cat "''${t%/type}/online" 2>/dev/null || echo 0)
            break
          fi
        done

        icons=(󰁺 󰁻 󰁼 󰁽 󰁾 󰁿 󰂀 󰂁 󰂂 󰁹)
        i=$(( capacity / 10 - 1 )); [ "$i" -lt 0 ] && i=0; [ "$i" -gt 9 ] && i=9
        icon=''${icons[$i]}
        class=ok
        if [ "$status" = Charging ]; then icon=󰂄; class=charging
        elif [ "$ac" = 1 ]; then icon=󰚥; class=plugged
        elif [ "$capacity" -le 20 ]; then class=critical
        elif [ "$capacity" -le 30 ]; then class=warning
        fi

        case "$status" in
          Charging) status_es="cargando" ;;
          Discharging) status_es="descargando" ;;
          Full) status_es="completa" ;;
          "Not charging") status_es="sin cargar" ;;
          *) status_es="$status" ;;
        esac

        tip="Batería: $capacity%"
        if [ "$energy_full" -gt 0 ]; then
          tip="$tip ($(wh "$energy_now") Wh / $(wh "$energy_full") Wh)"
        fi
        tip="$tip, $status_es"

        if [ "$behaviour" = inhibit-charge ]; then
          tip="$tip"$'\n'"Perfil de carga: solo AC"
        elif [ -n "$start" ] && [ -n "$stop" ]; then
          tip="$tip"$'\n'"Perfil de carga: $start-$stop%"
        fi

        if [ "$ac" = 1 ]; then
          tip="$tip"$'\n'"Cargador: conectado"
        else
          tip="$tip"$'\n'"Cargador: desconectado"
        fi

        if [ "$power_now" -gt 0 ]; then
          tip="$tip"$'\n'"Consumo: $(wh "$power_now") W"
          # µWh / µW = hours
          if [ "$status" = Discharging ] && [ "$energy_now" -gt 0 ]; then
            tip="$tip"$'\n'$(awk -v e="$energy_now" -v p="$power_now" \
              'BEGIN { m = int(e / p * 60); printf "Tiempo restante: %dh %02dm", int(m / 60), m % 60 }')
          elif [ "$status" = Charging ] && [ "$energy_full" -gt 0 ]; then
            tip="$tip"$'\n'$(awk -v e="$energy_now" -v f="$energy_full" -v p="$power_now" \
              'BEGIN { m = int((f - e) / p * 60); printf "Tiempo hasta carga completa: %dh %02dm", int(m / 60), m % 60 }')
          fi
        fi

        if [ "$energy_design" -gt 0 ] && [ "$energy_full" -gt 0 ]; then
          tip="$tip"$'\n'"Salud: $(awk -v f="$energy_full" -v d="$energy_design" 'BEGIN { printf "%d", f * 100 / d }')%"
        fi

        jq -nc --arg text "<span size='15pt'>$icon</span>"$'\n'"$capacity" \
          --arg tooltip "$tip" --arg class "$class" \
          '{text: $text, tooltip: $tooltip, class: $class}'
      }

      last=
      emit() { out=$(build); if [ "$out" != "$last" ]; then echo "$out"; last=$out; fi; }

      emit
      {
        udevadm monitor --udev --subsystem-match=power_supply &
        while sleep 15; do echo tick; done
      } | while read -r _; do emit; done
    '';
  };

  # Charge profile picker, opened by clicking the battery pill. Same three
  # profiles as the `just battery-*` recipes; uses only the sudo rules
  # modules/core/users.nix already grants (tlp and the charge_behaviour tee),
  # through the /run/current-system paths those rules match.
  chargeMenu = pkgs.writeShellApplication {
    name = "charge-profile-menu";
    runtimeInputs = [
      pkgs.rofi
      pkgs.procps
      pkgs.gnugrep
    ]
    ++ lib.optional config.osd.enable config.services.swayosd.package;
    text = ''
      # Clicking the pill again closes the menu.
      if pgrep -f 'rofi -dmenu -p Carga' > /dev/null; then
        pkill -f 'rofi -dmenu -p Carga' || true
        exit 0
      fi

      bat=/sys/class/power_supply/BAT0
      sw=/run/current-system/sw/bin
      behaviour=$(grep -oP '\[\K[^\]]+' "$bat/charge_behaviour" 2>/dev/null || echo auto)
      stop=$(cat "$bat/charge_stop_threshold" 2>/dev/null || echo 80)
      if [ "$behaviour" = inhibit-charge ]; then current=2
      elif [ "$stop" -ge 100 ]; then current=1
      else current=0
      fi

      THEME='
      * { bg: ${p.base}; bg-alt: ${p.surface}; sel: ${p.hover}; border: ${p.border};
          fg: ${p.text}; dim: ${p.dim}; accent: ${p.green};
          background-color: transparent; text-color: @fg;
          font: "JetBrainsMono Nerd Font Propo 11"; }
      window { location: south west; anchor: south west; x-offset: 56px; y-offset: -60px;
               width: 330px; background-color: @bg; border: 2px solid; border-color: @border;
               border-radius: 14px; padding: 12px; }
      mainbox { spacing: 8px; children: [ inputbar, listview ]; }
      inputbar { children: [ prompt ]; padding: 0 4px; }
      prompt { text-color: @accent; }
      listview { lines: 3; spacing: 4px; fixed-height: false; scrollbar: false; }
      element { padding: 8px 10px; border-radius: 10px; }
      element normal.normal, element alternate.normal { background-color: transparent; text-color: @fg; }
      element normal.active, element alternate.active { background-color: transparent; }
      element selected.normal, element selected.active { background-color: @sel; text-color: @accent; }
      element normal.active, element alternate.active { text-color: @accent; }
      element-text { text-color: inherit; }
      '

      # Thresholds come from services.tlp.settings in the host config, so they
      # are defined in one place.
      tstart=$(grep -oP '^START_CHARGE_THRESH_BAT0=\K[0-9]+' /etc/tlp.conf 2>/dev/null || echo "?")
      tstop=$(grep -oP '^STOP_CHARGE_THRESH_BAT0=\K[0-9]+' /etc/tlp.conf 2>/dev/null || echo "?")
      range="$tstart-$tstop%"

      choice=$(printf '%s\n' \
        "󰌪  Longevidad  ($range)" \
        "󰁹  Carga completa  (100%)" \
        "󰚥  Solo AC  (no carga)" \
        | rofi -dmenu -p "Carga" -i -no-custom -no-config -format i \
            -selected-row "$current" -a "$current" -theme-str "$THEME") || exit 0

      case "$choice" in
        0)
          echo auto | sudo "$sw/tee" "$bat/charge_behaviour" > /dev/null
          # No numbers: TLP restores the thresholds from its config.
          sudo "$sw/tlp" setcharge > /dev/null
          msg="Perfil de carga: longevidad ($range)" ;;
        1)
          echo auto | sudo "$sw/tee" "$bat/charge_behaviour" > /dev/null
          sudo "$sw/tlp" fullcharge BAT0 > /dev/null
          msg="Perfil de carga: completa (100%)" ;;
        2)
          echo inhibit-charge | sudo "$sw/tee" "$bat/charge_behaviour" > /dev/null
          msg="Perfil de carga: solo AC" ;;
        *) exit 0 ;;
      esac
      ${
        if config.osd.enable then
          ''swayosd-client --custom-icon battery-good-charging-symbolic --custom-message "$msg"''
        else
          ''echo "$msg"''
      }
    '';
  };

  micMuteSync = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; f=/sys/class/leds/platform::micmute/brightness; [ -w $f ] && { wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED && echo 1 > $f || echo 0 > $f; }";

  # Bottom groups open upwards, away from the screen edge.
  drawer = {
    transition-duration = 250;
    transition-left-to-right = false;
    children-class = "drawer-child";
  };
in
{
  options.waybar = {
    enable = lib.mkEnableOption "Enables Waybar status bar";
    battery.enable = lib.mkEnableOption "laptop modules: battery and screen brightness";
    hibernate.enable = lib.mkEnableOption "a Hibernate button in the power drawer (only where swap and resume are set up)";
    chargeProfiles.enable = lib.mkEnableOption "picking the charge profile by clicking the battery pill (needs TLP and the sudo rules in modules/core/users.nix)";
  };

  config = lib.mkIf cfg.enable {
    # TZ: the clock module ignores /etc/localtime on some hosts; this was
    # set on the old sway startup command.
    systemd.user.services.waybar.Service = {
      Environment = [ "TZ=America/Argentina/Buenos_Aires" ];
      Restart = lib.mkForce "always";
      RestartSec = 1;
    };

    home.packages = [
      pkgs.pwvucontrol # audio mixer (pipewire-native, GTK4)
      overskride # bluetooth manager (modern, GTK4), through the launcher above
      pkgs.networkmanagerapplet # provides nm-connection-editor
    ];

    programs.waybar = {
      enable = true;
      # Run as a user service instead of a sway `startup` command, so it
      # comes back on its own. A deploy that restarts PipeWire makes waybar
      # 0.15 abort ("pa_context_connect() failed"), and sway never relaunches
      # its startup commands. Commands below use store paths because the
      # service PATH on non-NixOS hosts lacks the Nix profile.
      systemd.enable = true;

      # ============================================================
      # Layout: vertical bar on the left. Clock on top, workspaces in
      # the middle, system pills at the bottom. Pills that have more
      # to show are drawers (Waybar's group "drawer"): hovering the
      # icon slides out a slider or extra buttons, as in GNOME's and
      # Windows 11's quick settings.
      # Pattern from the Waybar wiki (Module: Group) and configs such
      # as ashish-kus/waybar-minimal; event-driven native modules
      # instead of polling scripts.
      # ============================================================
      settings = [
        {
          layer = "top";
          position = "left";
          width = 40;
          spacing = 0;
          margin-top = 4;
          margin-bottom = 4;
          margin-left = 4;

          # Clock, then the tray (nm-applet is the Wi-Fi picker) and the
          # notification bell right under it.
          modules-left = [
            "clock"
            "tray"
          ]
          ++ lib.optional config.swaync.enable "custom/notification"
          ++ lib.optional config.wifiPicker.enable "custom/wifi"
          ++ lib.optional config.clipboard.enable "custom/clipboard"
          ++ lib.optional config.nightLight.enable "custom/nightlight";
          modules-center = [ "sway/workspaces" ];
          # No separate network pill: nm-applet in the tray covers Wi-Fi.
          modules-right = [
            "group/audio"
          ]
          ++ lib.optionals cfg.battery.enable [ "group/display" ]
          ++ [ "bluetooth" ]
          ++ lib.optionals cfg.battery.enable [ "custom/battery" ]
          ++ [ "group/power" ];

          "sway/workspaces" = {
            disable-scroll = true;
            all-outputs = true;
            format = "{index}";
          };

          clock = {
            format = "{:%H\n%M}";
            tooltip-format = "<big>{:%A %d de %B}</big>\n<tt><small>{calendar}</small></tt>";
            calendar = {
              mode = "month";
              weeks-pos = "right";
              on-scroll = 1;
              format = {
                months = "<span color='${p.yellow}'><b>{}</b></span>";
                days = "<span color='${p.text}'>{}</span>";
                weeks = "<span color='${p.blue}'><b>W{}</b></span>";
                weekdays = "<span color='${p.orange}'><b>{}</b></span>";
                today = "<span color='${p.red}'><b><u>{}</u></b></span>";
              };
            };
            actions = {
              on-scroll-up = "shift_up";
              on-scroll-down = "shift_down";
              on-click-right = "mode";
            };
          };

          tray = {
            icon-size = 16;
            spacing = 8;
            show-passive-items = true; # dimmed by the .passive CSS rule
          };

          # ---------- Notification center (SwayNC) ----------
          # Pattern from the SwayNC README: swaync-client streams the state.
          "custom/notification" = {
            exec = "${config.services.swaync.package}/bin/swaync-client --subscribe-waybar";
            return-type = "json";
            escape = true;
            format = "{icon}";
            format-icons = {
              notification = "󰂚";
              none = "󰂜";
              dnd-notification = "󰂛";
              dnd-none = "󰂛";
              inhibited-notification = "󰂚";
              inhibited-none = "󰂜";
              dnd-inhibited-notification = "󰂛";
              dnd-inhibited-none = "󰂛";
            };
            tooltip = false;
            on-click = "${config.services.swaync.package}/bin/swaync-client --toggle-panel --skip-wait";
            on-click-right = "${config.services.swaync.package}/bin/swaync-client --toggle-dnd --skip-wait";
          };

          # ---------- Wi-Fi: click to pick a network from a searchable list ----------
          "custom/wifi" = {
            format = "󰖩";
            tooltip-format = "Redes Wi-Fi";
            on-click = config.wifiPicker.pickerCommand;
          };

          # ---------- Clipboard history: click to pick, right click to clear ----------
          "custom/clipboard" = {
            format = "󰨸";
            tooltip-format = "Historial del portapapeles\nClic derecho: borrar";
            on-click = config.clipboard.pickerCommand;
            on-click-right = config.clipboard.wipeCommand;
          };

          # ---------- Night light: click to turn off or on ----------
          "custom/nightlight" = {
            exec = config.nightLight.statusCommand;
            return-type = "json";
            interval = 30;
            signal = config.nightLight.waybarSignal;
            on-click = config.nightLight.toggleCommand;
          };

          # ---------- Audio: icon + %, hover shows the mic ----------
          # No "pulseaudio/slider" here: it drove Bluetooth headsets to
          # volume 0 in calls. In the mono headset profile WirePlumber's
          # stereo loopback sink reports [v, 0] through PulseAudio; the
          # slider read the average (v/2) and wrote it back, halving the
          # volume until it hit 0. Scroll on the icon changes the volume.
          # Details: docs/bluetooth-call-volume.md.
          "group/audio" = {
            orientation = "inherit";
            inherit drawer;
            modules = [
              "wireplumber"
              "wireplumber#mic"
            ];
          };
          wireplumber = {
            justify = "center"; # center the shorter line of the two
            format = "<span size='15pt'>{icon}</span>\n{volume}";
            format-muted = "<span size='15pt'>󰝟</span>\nmute";
            format-icons = [
              "󰕿"
              "󰖀"
              "󰕾"
            ];
            max-volume = 140;
            scroll-step = 5;
            tooltip-format = "Volumen: {volume}%";
            on-click = "${pwvucontrolToggle}/bin/toggle-pwvucontrol";
            on-click-right = "${pkgs.wireplumber}/bin/wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          };
          "wireplumber#mic" = {
            node-type = "Audio/Source";
            format = "󰍬";
            format-muted = "󰍭";
            tooltip-format = "Micrófono: {volume}%";
            on-click = micMuteSync;
            scroll-step = 5;
          };

          # ---------- Screen brightness (laptop) ----------
          "group/display" = {
            orientation = "inherit";
            inherit drawer;
            modules = [
              "backlight"
              "backlight/slider"
            ];
          };
          backlight = {
            justify = "center"; # center the shorter line of the two
            format = "<span size='15pt'>{icon}</span>\n{percent}";
            format-icons = [
              "󰃞"
              "󰃟"
              "󰃠"
            ];
            tooltip-format = "Brillo: {percent}%";
            on-scroll-up = "${pkgs.brightnessctl}/bin/brightnessctl s 5%+";
            on-scroll-down = "${pkgs.brightnessctl}/bin/brightnessctl s 5%-";
          };
          "backlight/slider" = {
            min = 5;
            max = 100;
            orientation = "vertical";
          };

          bluetooth = {
            format = "󰂯";
            format-off = "󰂲";
            format-disabled = "󰂲";
            format-connected = "󰂱";
            tooltip-format = "{controller_alias}: {status}";
            tooltip-format-connected = "{controller_alias}\n{device_enumerate}";
            tooltip-format-enumerate-connected = "{device_alias}";
            tooltip-format-enumerate-connected-battery = "{device_alias} ({device_battery_percentage}%)";
            on-click = "${overskrideToggle}/bin/toggle-overskride";
          };

          # ---------- Battery (laptop): full details in the tooltip ----------
          "custom/battery" = {
            justify = "center"; # center the shorter line of the two
            exec = "${batteryStatus}/bin/waybar-battery";
            return-type = "json";
            restart-interval = 5;
          }
          // lib.optionalAttrs cfg.chargeProfiles.enable {
            on-click = "${chargeMenu}/bin/charge-profile-menu";
          };

          # ---------- Power: hover shows lock / suspend / logout / reboot / off ----------
          "group/power" = {
            orientation = "inherit";
            inherit drawer;
            modules = [
              "custom/power"
              "custom/lock"
              "custom/suspend"
            ]
            ++ lib.optional cfg.hibernate.enable "custom/hibernate"
            ++ [
              "custom/logout"
              "custom/reboot"
              "custom/shutdown"
            ];
          };
          "custom/power" = {
            format = "⏻";
            tooltip = false;
          };
          "custom/lock" = {
            format = "󰌾";
            tooltip-format = "Bloquear";
            # On release: see custom/suspend.
            on-click-release = "${config.programs.veila.package}/bin/veila lock";
          };
          "custom/suspend" = {
            format = "󰤄";
            tooltip-format = "Suspender";
            # Where hibernation works, suspend first and hibernate after the
            # delay set in the host's systemd.sleep settings.
            # Fire on release, not press. On press, the lock screen (Veila
            # locks before sleep) or the sleep itself takes the button release
            # away from waybar, GTK keeps the pointer grab on this button, and
            # every later click anywhere on the bar runs it again.
            on-click-release =
              if cfg.hibernate.enable then "systemctl suspend-then-hibernate" else "systemctl suspend";
          };
          "custom/hibernate" = {
            format = "󰋊";
            tooltip-format = "Hibernar";
            # On release, same reason as custom/suspend.
            on-click-release = "systemctl hibernate";
          };
          "custom/logout" = {
            format = "󰍃";
            tooltip-format = "Cerrar sesión";
            on-click = confirm "Cerrar sesión" "${pkgs.sway}/bin/swaymsg exit";
          };
          "custom/reboot" = {
            format = "󰜉";
            tooltip-format = "Reiniciar";
            on-click = confirm "Reiniciar" "systemctl reboot";
          };
          "custom/shutdown" = {
            format = "󰐥";
            tooltip-format = "Apagar";
            on-click = confirm "Apagar" "systemctl poweroff";
          };
        }
      ];

      # ============================================================
      # CSS: gruvbox dark, one pill per module/group, accent by color
      # ============================================================
      style = ''
        @define-color base    ${p.base};
        @define-color surface ${p.surface};
        @define-color hover   ${p.hover};
        @define-color border  ${p.border};
        @define-color muted   ${p.muted};
        @define-color text    ${p.text};
        @define-color red     ${p.red};
        @define-color green   ${p.green};
        @define-color yellow  ${p.yellow};
        @define-color orange  ${p.orange};
        @define-color blue    ${p.blue};
        @define-color purple  ${p.purple};
        @define-color aqua    ${p.aqua};

        * {
          border: none;
          border-radius: 0;
          /* Propo: icons get their own width and center in the pill; the plain
             variant draws them two cells wide, pushed to the left. */
          font-family: "JetBrainsMono Nerd Font Propo", "Symbols Nerd Font", monospace;
          font-size: 14px;
          font-weight: 600;
          min-height: 0;
          padding: 0;
          margin: 0;
        }

        window#waybar {
          background: transparent;
          color: @text;
        }

        tooltip {
          background: @base;
          border: 1px solid @border;
          border-radius: 10px;
        }
        tooltip label {
          color: @text;
          font-size: 12px;
          padding: 4px 6px;
        }

        /* ---- Pills ---- */
        #clock,
        #tray,
        #workspaces,
        #audio,
        #display,
        #bluetooth,
        #custom-notification,
        #custom-wifi,
        #custom-clipboard,
        #custom-nightlight,
        #custom-battery,
        #power {
          background: @base;
          border: 1px solid @border;
          border-radius: 12px;
          margin: 3px 2px;
          padding: 6px 0;
        }

        /* Waybar 0.16 packs a custom module's label inside a box at its
           natural width, aligned left, so these pills shrink and drift off
           center. Give them the full pill width, like the other pills
           (40px border box minus the 1px border on each side). */
        #custom-notification,
        #custom-wifi,
        #custom-clipboard,
        #custom-nightlight,
        #custom-battery {
          min-width: 38px;
        }
        /* Same inside the power drawer: 38px pill content minus the 3px
           side margins set below. */
        #custom-power, #custom-lock, #custom-suspend, #custom-hibernate,
        #custom-logout, #custom-reboot, #custom-shutdown {
          min-width: 32px;
        }

        /* Modules inside a group share the group's pill. */
        #wireplumber, #wireplumber.mic, #backlight,
        #custom-power, #custom-lock, #custom-suspend, #custom-hibernate,
        #custom-logout, #custom-reboot, #custom-shutdown {
          padding: 4px 0;
          border-radius: 8px;
          margin: 0 3px;
          transition: background 150ms ease, color 150ms ease;
        }
        #wireplumber:hover, #backlight:hover, #custom-battery:hover,
        #custom-lock:hover, #custom-suspend:hover, #custom-hibernate:hover, #custom-logout:hover,
        #custom-reboot:hover, #custom-shutdown:hover,
        #bluetooth:hover {
          background: @hover;
        }

        /* Two-line modules: icon over a small number. */
        #wireplumber, #backlight, #custom-battery {
          font-size: 11px;
        }

        /* ---- Clock ---- */
        #clock {
          color: @aqua;
          font-size: 13px;
          font-weight: bold;
        }

        /* ---- Tray ---- */
        #tray > .passive { opacity: 0.6; }
        #tray > .needs-attention { background: @red; border-radius: 6px; }

        /* ---- Workspaces ---- */
        #workspaces { padding: 3px; }
        #workspaces button {
          padding: 4px 0;
          margin: 2px 0;
          color: @muted;
          border-radius: 8px;
          transition: background 150ms ease, color 150ms ease;
        }
        #workspaces button:hover { background: @hover; color: @text; }
        #workspaces button.focused { background: @yellow; color: @base; }
        #workspaces button.urgent { background: @red; color: @base; }

        /* ---- Audio ---- */
        #wireplumber { color: @yellow; }
        #wireplumber.muted { color: @muted; }
        #wireplumber.mic { color: @purple; font-size: 14px; }
        #wireplumber.mic.muted { color: @red; }

        /* ---- Vertical sliders (drawer children) ---- */
        #backlight-slider {
          margin: 6px 0;
        }
        #backlight-slider slider {
          min-height: 0;
          min-width: 0;
          opacity: 0;
          background: none;
          border: none;
          box-shadow: none;
        }
        #backlight-slider trough {
          min-height: 90px;
          min-width: 8px;
          border-radius: 4px;
          background: @hover;
        }
        #backlight-slider highlight { min-width: 8px; border-radius: 4px; background: @orange; }

        /* ---- Display ---- */
        #backlight { color: @orange; }

        /* ---- Notifications: yellow when there are unread ones ---- */
        #custom-notification { color: @muted; padding: 8px 0; font-size: 16px; }
        #custom-notification.notification,
        #custom-notification.inhibited-notification { color: @yellow; }
        #custom-notification.dnd-notification,
        #custom-notification.dnd-none,
        #custom-notification.dnd-inhibited-notification,
        #custom-notification.dnd-inhibited-none { color: @red; }
        #custom-notification:hover { background: @hover; }

        /* ---- Clipboard history and night light ---- */
        #custom-wifi { color: @blue; padding: 8px 0; font-size: 16px; }
        #custom-wifi:hover { background: @hover; }
        #custom-clipboard { color: @blue; padding: 8px 0; font-size: 16px; }
        #custom-nightlight { padding: 8px 0; font-size: 16px; }
        #custom-nightlight.on { color: @orange; }
        #custom-nightlight.off { color: @muted; }
        #custom-clipboard:hover, #custom-nightlight:hover { background: @hover; }

        /* ---- Bluetooth ---- */
        #bluetooth { color: @blue; padding: 8px 0; }
        #bluetooth.off, #bluetooth.disabled { color: @muted; }
        #bluetooth.connected { color: @aqua; }

        /* ---- Battery ---- */
        #custom-battery { color: @green; }
        #custom-battery.charging, #custom-battery.plugged { color: @aqua; }
        #custom-battery.warning { color: @orange; }
        #custom-battery.critical {
          color: @red;
          animation: blink 1s ease-in-out infinite alternate;
        }
        @keyframes blink { to { color: @text; } }

        /* ---- Power ---- */
        #custom-power { color: @red; font-size: 16px; }
        #custom-lock { color: @yellow; }
        #custom-suspend { color: @blue; }
        #custom-hibernate { color: @aqua; }
        #custom-logout { color: @purple; }
        #custom-reboot { color: @orange; }
        #custom-shutdown { color: @red; }
        #custom-shutdown:hover { background: @red; color: @base; }
      '';
    };
  };
}
