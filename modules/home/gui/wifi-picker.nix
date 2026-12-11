{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.wifiPicker;

  # Wi-Fi picker in rofi. nm-applet draws every network in one tall menu
  # with no scroll and no search; with many networks around it is unusable.
  # This lists them in rofi instead, strongest first, one line per name,
  # searchable by typing.
  picker = pkgs.writeShellApplication {
    name = "wifi-picker";
    runtimeInputs = [
      pkgs.networkmanager
      pkgs.rofi
      pkgs.libnotify
      pkgs.procps
      pkgs.gawk
    ];
    text = ''
      # Opening it again (pill click) closes it.
      if pgrep -f 'rofi -dmenu -p Wi-Fi' > /dev/null; then
        pkill -f 'rofi -dmenu -p Wi-Fi' || true
        exit 0
      fi

      # Ask for a fresh scan, but do not wait for it: the list below shows
      # what NetworkManager already knows. It fails if one just ran.
      nmcli dev wifi rescan > /dev/null 2>&1 || true

      # --escape no: SSIDs may contain ":", and SSID is the last field.
      # Same name on several access points: keep the strongest one.
      list=$(
        nmcli -t --escape no -f IN-USE,SIGNAL,SECURITY,SSID dev wifi list \
          | awk -F: '
              $4 == "" { next }
              {
                ssid = $4
                for (i = 5; i <= NF; i++) ssid = ssid ":" $i
                score = ($1 == "*") ? 999 : $2 + 0
                if (!(ssid in best) || score > best[ssid]) {
                  best[ssid] = score
                  sig[ssid] = $2
                  sec[ssid] = $3
                  use[ssid] = $1
                }
              }
              END {
                for (s in best) {
                  lock = (sec[s] == "" || sec[s] == "--") ? " " : "󰌾"
                  mark = (use[s] == "*") ? "●" : " "
                  printf "%s\t%s %3d%%  %s  %s\n", best[s], mark, sig[s], lock, s
                }
              }' \
          | sort -t$'\t' -k1,1nr | cut -f2-
      )

      if [ -z "$list" ]; then
        notify-send "Wi-Fi" "No hay redes a la vista (¿Wi-Fi apagado?)" || true
        exit 0
      fi

      choice=$(
        printf '%s\n' "$list" | rofi -dmenu -p Wi-Fi -i -no-custom \
          -theme-str 'window { width: 520px; } listview { lines: 12; } entry { placeholder: "Buscar red..."; }'
      ) || true
      [ -n "$choice" ] || exit 0

      # Line format: "<mark> <signal>%  <lock>  <ssid>". Drop the three
      # columns before the name.
      ssid=$(printf '%s' "$choice" | sed -E 's/^. +[0-9]+%  .  //')
      secure=1
      case "$choice" in *"%   "*) secure=0 ;; esac

      connect() {
        if nmcli connection show id "$ssid" > /dev/null 2>&1; then
          nmcli connection up id "$ssid"
        elif [ "$secure" = 0 ]; then
          nmcli dev wifi connect "$ssid"
        else
          pass=$(rofi -dmenu -p "Clave de $ssid" -password -no-custom \
            -theme-str 'window { width: 520px; } listview { lines: 0; }' < /dev/null) || true
          [ -n "$pass" ] || return 0
          nmcli dev wifi connect "$ssid" password "$pass"
        fi
      }

      if out=$(connect 2>&1); then
        notify-send "Wi-Fi" "Conectado a $ssid" || true
      else
        notify-send -u critical "Wi-Fi" "No se pudo conectar a $ssid: $out" || true
      fi
    '';
  };
in
{
  options.wifiPicker = {
    enable = lib.mkEnableOption "rofi Wi-Fi picker with a waybar pill (nm-applet's list is unusable with many networks)";

    pickerCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${picker}/bin/wifi-picker";
      description = "Command that opens the picker. Used by the waybar pill.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ picker ];

    # mkOptionDefault, same as clipboard.nix: a plain definition would
    # replace all of sway.nix's bindings.
    wayland.windowManager.sway.config.keybindings =
      let
        mod = config.wayland.windowManager.sway.config.modifier;
      in
      lib.mkOptionDefault {
        "${mod}+Shift+w" = "exec ${picker}/bin/wifi-picker";
      };
  };
}
