{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.osd;
  p = config.theme.palette;
  swayosd = config.services.swayosd.package;

  # SwayOSD's own caps lock detection needs a root libinput backend that only
  # reacts to a physical KEY_CAPSLOCK. Here Caps Lock is toggled with both
  # Shifts (xkb shift:both_capslock), so watch the keyboard LEDs instead: they
  # follow the xkb lock state no matter which keys toggled it.
  capsWatcher = pkgs.writeShellApplication {
    name = "osd-capslock-watcher";
    runtimeInputs = [ swayosd ];
    # Polls with builtins only (no fork per tick): read -t on a pipe that never
    # gets data acts as a sleep.
    text = ''
      declare -A last
      exec {never}<> <(:)
      while true; do
        # Grouped keyboards (built-in plus external) share the lock state, so
        # one toggle flips several LEDs: show a single popup per tick.
        changed=
        for led in /sys/class/leds/*::capslock; do
          [ -e "$led/brightness" ] || continue
          name=''${led##*/}
          read -r v < "$led/brightness" || continue
          if [ -n "''${last[$name]:-}" ] && [ "''${last[$name]}" != "$v" ]; then
            changed=$name
          fi
          last[$name]=$v
        done
        if [ -n "$changed" ]; then
          swayosd-client --caps-lock-led "$changed" || true
        fi
        read -r -t 0.2 -u "$never" _ || true
      done
    '';
  };
  # Mic mute key: toggle with wpctl (synchronous, so the ThinkPad mic LED
  # read sees the new state), then show a read-only popup. swayosd-client's
  # own --input-volume changes state asynchronously and races the LED.
  # Debounced: on the ubuntu-gocloud Lenovo the key comes from "Ideapad extra
  # buttons", which sends XF86AudioMicMute twice per press, so a second run
  # within 400 ms is ignored (otherwise it unmutes right away).
  micToggle = pkgs.writeShellApplication {
    name = "osd-mic-toggle";
    runtimeInputs = [
      swayosd
      pkgs.wireplumber
      pkgs.gnugrep
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      stamp="''${XDG_RUNTIME_DIR:-/tmp}/osd-mic-toggle.stamp"
      exec 9>"$stamp.lock"
      flock 9
      now=$(date +%s%N)
      last=$(cat "$stamp" 2>/dev/null || echo 0)
      if (( now - last < 400000000 )); then exit 0; fi
      echo "$now" > "$stamp"

      wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
      if wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED; then
        muted=1 icon=microphone-sensitivity-muted-symbolic msg="Micrófono silenciado"
      else
        muted=0 icon=microphone-sensitivity-high-symbolic msg="Micrófono activado"
      fi
      led=/sys/class/leds/platform::micmute/brightness
      if [ -w "$led" ]; then echo "$muted" > "$led"; fi
      swayosd-client --custom-icon "$icon" --custom-message "$msg"
    '';
  };
  # Volume keys: change the volume with wpctl and show a read-only popup.
  # swayosd-client's own --output-volume goes through PulseAudio, which in a
  # Bluetooth call reports a wrong volume: the headset profile is mono, but
  # WirePlumber's loopback sink in front of it is stereo, and pipewire-pulse
  # pads the missing channel with 0. SwayOSD averaged that to half the real
  # volume, so the popup was wrong and its max_volume cap let the real
  # volume go to twice the limit. wpctl reads the real value.
  # Details: docs/bluetooth-call-volume.md.
  maxVolume = 140; # percent
  volume = pkgs.writeShellApplication {
    name = "osd-volume";
    runtimeInputs = [
      swayosd
      pkgs.wireplumber
      pkgs.gawk
    ];
    text = ''
      sink=@DEFAULT_AUDIO_SINK@
      case "''${1:-}" in
        raise) wpctl set-volume -l ${toString (maxVolume / 100.0)} "$sink" 5%+ ;;
        lower) wpctl set-volume "$sink" 5%- ;;
        mute-toggle) wpctl set-mute "$sink" toggle ;;
        *) echo "usage: osd-volume raise|lower|mute-toggle" >&2; exit 2 ;;
      esac
      # "Volume: 0.75" or "Volume: 0.75 [MUTED]"
      state=$(wpctl get-volume "$sink")
      percent=$(awk '{ printf "%d", $2 * 100 + 0.5 }' <<< "$state")
      progress=$(awk '{ v = $2 * 100 / ${toString maxVolume}; printf "%.2f", (v > 1 ? 1 : v) }' <<< "$state")
      if [[ $state == *MUTED* ]]; then
        swayosd-client --custom-icon audio-volume-muted-symbolic --custom-message "Silenciado"
        exit
      fi
      if [ "$percent" -eq 0 ]; then icon=audio-volume-muted-symbolic
      elif [ "$percent" -lt 34 ]; then icon=audio-volume-low-symbolic
      elif [ "$percent" -lt 67 ]; then icon=audio-volume-medium-symbolic
      else icon=audio-volume-high-symbolic
      fi
      swayosd-client --custom-icon "$icon" --custom-progress "$progress" \
        --custom-progress-text "$percent%"
    '';
  };
  # Media keys: run playerctl, then show the track as a swaync notification
  # with its cover. SwayOSD can only show an icon and one line of text.
  # The notification is transient (kept out of the panel), low urgency (no
  # sound, hidden in DND), and each press replaces the previous popup.
  media = pkgs.writeShellApplication {
    name = "osd-media";
    runtimeInputs = [
      pkgs.playerctl
      pkgs.libnotify
      pkgs.curl
      pkgs.coreutils
    ];
    text = ''
      action=''${1:-}
      case "$action" in
        play-pause | next | previous) ;;
        *) echo "usage: osd-media play-pause|next|previous" >&2; exit 2 ;;
      esac
      meta() { playerctl metadata --format "$1" 2>/dev/null || true; }
      before=$(meta '{{mpris:trackid}}{{xesam:title}}')
      playerctl "$action" || exit 0
      # Players update their metadata a moment after the command returns.
      if [ "$action" != play-pause ]; then
        for _ in $(seq 30); do
          [ "$(meta '{{mpris:trackid}}{{xesam:title}}')" != "$before" ] && break
          sleep 0.05
        done
      fi
      title=$(meta '{{xesam:title}}')
      [ -n "$title" ] || exit 0
      artist=$(meta '{{xesam:artist}}')
      album=$(meta '{{xesam:album}}')
      art=$(meta '{{mpris:artUrl}}')
      status=$(playerctl status 2>/dev/null || true)

      # swaync renders Pango markup in the body.
      esc() { local s=''${1//&/&amp;}; s=''${s//</&lt;}; printf '%s' "''${s//>/&gt;}"; }
      body=$(esc "$artist")
      [ -n "$album" ] && body+=$'\n'$(esc "$album")
      [ "$status" = Paused ] && body="<i>En pausa</i>"$'\n'$body

      icon=audio-x-generic
      case "$art" in
        file://*) icon=''${art#file://} ;;
        http*://*)
          cache=''${XDG_CACHE_HOME:-$HOME/.cache}/osd-media
          mkdir -p "$cache"
          file=$cache/$(printf '%s' "$art" | sha1sum | cut -d' ' -f1)
          if [ -s "$file" ] || curl -sfm 2 -o "$file" "$art"; then icon=$file; fi
          ;;
      esac

      idfile=''${XDG_RUNTIME_DIR:-/tmp}/osd-media.id
      id=$(cat "$idfile" 2>/dev/null || echo 0)
      notify-send -a "Música" -u low -t 3000 -i "$icon" \
        -h boolean:transient:true -r "$id" -p "$title" "$body" > "$idfile"
    '';
  };
in
{
  options.osd = {
    enable = lib.mkEnableOption "on-screen popups for volume, brightness, mic, media and caps lock (SwayOSD)";

    media.backend = lib.mkOption {
      type = lib.types.enum [
        "swayosd"
        "swaync"
      ];
      default = "swayosd";
      description = ''
        Where the media keys show the track. "swayosd": the SwayOSD popup,
        icon plus "artist - title" on one line. "swaync": a notification with
        the cover, title, artist and album (osd-media).
      '';
    };

    topMargin = lib.mkOption {
      type = lib.types.numbers.between 0.0 1.0;
      default = 0.88; # bottom center, like GNOME and Windows 11
      description = "Vertical position of the popup: 0 is the top edge, 0.5 the middle, 1 the bottom. It is always centered horizontally.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Without playerctld, a bare `playerctl` controls the first player on the
    # bus, which can be a paused browser tab (WhatsApp Web) instead of the
    # music app that is playing. playerctld tracks the last active player and
    # playerctl picks it first.
    services.playerctld.enable = true;

    services.swayosd = {
      enable = true;
      inherit (cfg) topMargin;
      stylePath = pkgs.writeText "swayosd-style.css" ''
        /* Gruvbox dark, matching waybar and SwayNC */
        window#osd {
          border-radius: 18px;
          border: 2px solid ${p.border};
          /* Opaque: over a video or game a translucent popup is hard to read. */
          background: ${p.base};
        }
        window#osd #container {
          margin: 18px 24px;
        }
        window#osd image,
        window#osd label {
          color: ${p.text};
          font-family: "JetBrainsMono Nerd Font", sans-serif;
          font-size: 15px;
          font-weight: bold;
        }
        /* The percentage label carries the theme's .title-4 class, which
           would otherwise override the size set above. */
        window#osd label,
        window#osd label.title-4 {
          margin-left: 12px;
          min-width: 3em;
          /* Bold at small sizes smears ("%" especially); semibold at 17px
             reads cleanly. Tabular digits keep the width steady. */
          font-size: 17px;
          font-weight: 600;
          font-feature-settings: "tnum";
        }
        window#osd progressbar:disabled,
        window#osd image:disabled {
          opacity: 0.45;
        }
        window#osd progressbar,
        window#osd segmentedprogress {
          min-height: 8px;
          min-width: 260px;
          border-radius: 999px;
          background: transparent;
          border: none;
        }
        window#osd trough,
        window#osd segment {
          min-height: inherit;
          border-radius: inherit;
          border: none;
          background: ${p.hover};
        }
        window#osd progress,
        window#osd segment.active {
          min-height: inherit;
          border-radius: inherit;
          border: none;
          background: ${p.yellow};
        }
        window#osd segment {
          margin-left: 8px;
        }
        window#osd segment:first-child {
          margin-left: 0;
        }
      '';
    };

    # Route the media keys through SwayOSD so each press shows the popup
    # (the volume and mic keys through the wrappers above). These replace
    # the plain wpctl/brightnessctl/playerctl bindings in sway.nix. Both sides use mkOptionDefault so the attribute sets merge
    # (a plain definition would win outright and drop every sway.nix binding),
    # and mkForce on each key wins the per-key conflict.
    wayland.windowManager.sway.config.keybindings =
      let
        osd = "exec ${swayosd}/bin/swayosd-client";
      in
      lib.mkOptionDefault (
        lib.mapAttrs (_: lib.mkForce) (
          {
            "--locked XF86AudioRaiseVolume" = "exec ${volume}/bin/osd-volume raise";
            "--locked XF86AudioLowerVolume" = "exec ${volume}/bin/osd-volume lower";
            "--locked XF86AudioMute" = "exec ${volume}/bin/osd-volume mute-toggle";
            "--locked XF86AudioMicMute" = "exec ${micToggle}/bin/osd-mic-toggle";
            "--locked XF86MonBrightnessUp" = "${osd} --brightness raise";
            "--locked XF86MonBrightnessDown" = "${osd} --brightness lower";
          }
          // (
            if cfg.media.backend == "swaync" then
              {
                "--locked XF86AudioPlay" = "exec ${media}/bin/osd-media play-pause";
                "--locked XF86AudioPause" = "exec ${media}/bin/osd-media play-pause";
                "--locked XF86AudioNext" = "exec ${media}/bin/osd-media next";
                "--locked XF86AudioPrev" = "exec ${media}/bin/osd-media previous";
              }
            else
              {
                "--locked XF86AudioPlay" = "${osd} --playerctl play-pause";
                "--locked XF86AudioPause" = "${osd} --playerctl play-pause";
                "--locked XF86AudioNext" = "${osd} --playerctl next";
                "--locked XF86AudioPrev" = "${osd} --playerctl prev";
              }
          )
        )
      );

    # Server-wide defaults; the server reads this file on start.
    xdg.configFile."swayosd/config.toml" = {
      source = (pkgs.formats.toml { }).generate "swayosd-config.toml" {
        server = {
          show_percentage = true;
          max_volume = maxVolume;
          duration = 1500;
        };
      };
      onChange = "${pkgs.systemd}/bin/systemctl --user try-restart swayosd.service";
    };

    systemd.user.services.osd-capslock-watcher = {
      Unit = {
        Description = "Show the caps lock OSD when the caps lock LED changes";
        # Not After=swayosd.service: swayosd orders itself after
        # graphical-session.target, and the target waits for every unit it
        # wants, this one included, so that made an ordering cycle and
        # systemd dropped this unit at login. The watcher only talks to the
        # server when the LED changes, so start order doesn't matter.
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${capsWatcher}/bin/osd-capslock-watcher";
        Restart = "always";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
