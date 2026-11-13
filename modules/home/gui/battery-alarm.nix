{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.batteryAlarm;

  # Two soft descending chords (C+E, then G+B), generated at build time.
  tone = pkgs.runCommand "battery-alarm-tone.wav" { nativeBuildInputs = [ pkgs.sox ]; } ''
    sox \
      "|sox -n -p synth 0.3 sine 523 sine 659 remix - fade h 0.05 0.3 0.15 vol 0.25" \
      "|sox -n -p synth 0.5 sine 392 sine 494 remix - fade h 0.05 0.5 0.3 vol 0.25" \
      -r 48000 -c 2 -b 16 $out
  '';

  alarm = pkgs.writeShellApplication {
    name = "battery-alarm";
    runtimeInputs = with pkgs; [
      systemd # systemctl
      alsa-utils
      pulseaudio # pactl
      pipewire # pw-play
      jq
      libnotify
      coreutils
    ];
    text = ''
      bat=/sys/class/power_supply/${cfg.battery}

      # Plays the tone on the built-in speakers at full volume, whatever the
      # current output, volume, mute or headphone state, then puts it all back.
      play_on_speakers() {
        card_dir=$(echo /sys/bus/pci/devices/${cfg.pciDevice}/sound/card*)
        card=''${card_dir##*card}
        [ -n "$card" ] && [ "$card" != "*" ] || return 0

        sink=$(pactl -f json list sinks | jq -r --arg c "$card" '
          [.[] | select(.properties["alsa.card"] == $c)]
          | (map(select(.name | test("Speaker"))) + .) | .[0].name // empty')

        # Save state
        automute=$(amixer -c "$card" sget 'Auto-Mute Mode' 2>/dev/null | sed -n "s/.*Item0: '\(.*\)'/\1/p")
        spk=$(amixer -c "$card" sget Speaker | grep -q '\[off\]' && echo off || echo on)
        spk_vol=$(amixer -c "$card" sget Speaker | sed -n 's/.*Front Left: Playback \([0-9]*\).*/\1/p')
        master=$(amixer -c "$card" sget Master | sed -n 's/.*Playback \([0-9]*\) .*\[\(on\|off\)\].*/\1 \2/p' | head -1)
        if [ -n "$sink" ]; then
          sink_vol=$(pactl get-sink-volume "$sink" | grep -o '[0-9]*%' | head -1)
          sink_mute=$(pactl get-sink-mute "$sink" | awk '{print $2}')
        fi

        # Force speakers on at full volume (Auto-Mute would silence them with
        # headphones plugged in)
        [ -n "$automute" ] && amixer -q -c "$card" sset 'Auto-Mute Mode' Disabled
        amixer -q -c "$card" sset Master 100% unmute
        amixer -q -c "$card" sset Speaker 100% unmute
        if [ -n "$sink" ]; then
          pactl set-sink-mute "$sink" 0
          pactl set-sink-volume "$sink" 100%
          pw-play --target "$sink" ${tone} || true
        else
          pw-play ${tone} || true
        fi

        # Restore
        if [ -n "$sink" ]; then
          pactl set-sink-volume "$sink" "$sink_vol"
          [ "$sink_mute" = yes ] && pactl set-sink-mute "$sink" 1
        fi
        amixer -q -c "$card" sset Speaker "$spk_vol" "$spk"
        [ -n "$master" ] && amixer -q -c "$card" sset Master "''${master% *}" "''${master#* }"
        [ -n "$automute" ] && amixer -q -c "$card" sset 'Auto-Mute Mode' "$automute"
        return 0
      }

      # True between quietStart and quietEnd (local time), wrapping past midnight.
      in_quiet_hours() {
        h=$(date +%-H)
        start=${toString cfg.quietStart}
        end=${toString cfg.quietEnd}
        if [ "$start" -le "$end" ]; then
          [ "$h" -ge "$start" ] && [ "$h" -lt "$end" ]
        else
          [ "$h" -ge "$start" ] || [ "$h" -lt "$end" ]
        fi
      }

      if [ "''${1:-}" = test ]; then
        play_on_speakers
        exit 0
      fi

      notified=0
      grace=0
      hibernate_broken=${if cfg.hibernateAt > 0 then "0" else "1"}
      while true; do
        capacity=$(cat "$bat/capacity" 2>/dev/null || echo 100)
        status=$(cat "$bat/status" 2>/dev/null || echo Unknown)
        if [ "$hibernate_broken" = 0 ] && [ "$status" = Discharging ] \
          && [ "$capacity" -le ${toString cfg.hibernateAt} ] && [ "$grace" -le 0 ]; then
          echo "battery at $capacity%, discharging: hibernating"
          notify-send -u critical "Batería crítica" "$capacity%. Hibernando en 5 segundos..." || true
          sleep 5
          # The charger may have been plugged in during the countdown.
          status=$(cat "$bat/status" 2>/dev/null || echo Unknown)
          if [ "$status" != Discharging ]; then
            echo "charger connected during countdown: not hibernating"
            continue
          fi
          if systemctl hibernate; then
            # systemctl returns right away; this sleep is paused while
            # hibernated, so it ends a few seconds after resume.
            sleep 15
            capacity=$(cat "$bat/capacity" 2>/dev/null || echo 0)
            notify-send -u critical "Enchufá el cargador" "Batería en $capacity%. Si no la enchufás, vuelve a hibernar en 2 minutos." || true
          else
            # Don't retry (and re-notify) every grace period when
            # hibernation itself is broken; the low-battery alarm keeps going.
            echo "hibernate failed: giving up until the charger is connected"
            notify-send -u critical "No se pudo hibernar" "Enchufá el cargador ya." || true
            hibernate_broken=1
          fi
          # Grace period so there is time to plug in the charger before
          # hibernating again. The low-battery beep keeps going meanwhile.
          grace=120
          notified=1
          continue
        fi
        if [ "$status" = Discharging ] && [ "$capacity" -le ${toString cfg.threshold} ]; then
          if [ "$notified" = 0 ]; then
            echo "battery at $capacity%, discharging: alarm on"
            notify-send -u critical "Batería baja" "$capacity% y descargando. Enchufá el cargador." || true
            notified=1
          fi
          if in_quiet_hours; then
            sleep 30
            grace=$((grace - 30))
          else
            play_on_speakers
            sleep ${toString cfg.interval}
            grace=$((grace - ${toString cfg.interval}))
          fi
        else
          if [ "$notified" = 1 ]; then
            echo "battery at $capacity%, $status: alarm off"
            notified=0
          fi
          # Only a charger ends the grace period and re-arms hibernation.
          if [ "$status" = Discharging ]; then
            grace=$((grace - 30))
          else
            grace=0
            hibernate_broken=${if cfg.hibernateAt > 0 then "0" else "1"}
          fi
          sleep 30
        fi
      done
    '';
  };
in
{
  options.batteryAlarm = {
    enable = lib.mkEnableOption "a loud alarm on the built-in speakers while the battery is low and discharging";

    threshold = lib.mkOption {
      type = lib.types.ints.between 1 100;
      default = 20;
      description = "Battery percentage at or below which the alarm starts.";
    };

    hibernateAt = lib.mkOption {
      type = lib.types.ints.between 0 100;
      default = 15;
      description = "Battery percentage at or below which the system hibernates while discharging. 0 disables it. Must not exceed threshold.";
    };

    interval = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = "Seconds between alarms while the battery stays low.";
    };

    quietStart = lib.mkOption {
      type = lib.types.ints.between 0 23;
      default = 22;
      description = "Hour (local time) when quiet hours start. No beeps until quietEnd; the notification still shows.";
    };

    quietEnd = lib.mkOption {
      type = lib.types.ints.between 0 23;
      default = 9;
      description = "Hour (local time) when quiet hours end. Set equal to quietStart to disable quiet hours.";
    };

    battery = lib.mkOption {
      type = lib.types.str;
      default = "BAT0";
      description = "Name of the battery under /sys/class/power_supply.";
    };

    pciDevice = lib.mkOption {
      type = lib.types.str;
      description = "PCI address of the audio controller that drives the built-in speakers (stable across boots, unlike the ALSA card index).";
      example = "0000:74:00.6";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.hibernateAt <= cfg.threshold;
        message = "batteryAlarm.hibernateAt (${toString cfg.hibernateAt}) must not exceed batteryAlarm.threshold (${toString cfg.threshold}).";
      }
    ];

    home.packages = [ alarm ];

    systemd.user.services.battery-alarm = {
      Unit = {
        Description = "Alarm on the built-in speakers while the battery is low and discharging";
        After = [
          "pipewire.service"
          "pipewire-pulse.service"
        ];
      };
      Service = {
        ExecStart = "${alarm}/bin/battery-alarm";
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
