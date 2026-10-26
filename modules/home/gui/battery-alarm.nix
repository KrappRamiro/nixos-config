{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.batteryAlarm;

  # Short 2 kHz triple beep, generated at build time.
  tone = pkgs.runCommand "battery-alarm-tone.wav" { nativeBuildInputs = [ pkgs.sox ]; } ''
    sox -n -r 48000 -c 2 -b 16 $out \
      synth 0.15 sine 2000 pad 0 0.1 repeat 2 vol 0.9
  '';

  alarm = pkgs.writeShellApplication {
    name = "battery-alarm";
    runtimeInputs = with pkgs; [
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

      if [ "''${1:-}" = test ]; then
        play_on_speakers
        exit 0
      fi

      notified=0
      while true; do
        capacity=$(cat "$bat/capacity" 2>/dev/null || echo 100)
        status=$(cat "$bat/status" 2>/dev/null || echo Unknown)
        if [ "$status" = Discharging ] && [ "$capacity" -lt ${toString cfg.threshold} ]; then
          if [ "$notified" = 0 ]; then
            echo "battery at $capacity%, discharging: alarm on"
            notify-send -u critical "Batería baja" "$capacity% y descargando. Enchufá el cargador." || true
            notified=1
          fi
          play_on_speakers
          sleep ${toString cfg.interval}
        else
          if [ "$notified" = 1 ]; then
            echo "battery at $capacity%, $status: alarm off"
            notified=0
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
      description = "Battery percentage below which the alarm starts.";
    };

    interval = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = "Seconds between alarms while the battery stays low.";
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
