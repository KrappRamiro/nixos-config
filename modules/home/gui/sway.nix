{
  lib,
  config,
  pkgs,
  ...
}:
let
  p = config.theme.palette;

  # Drop-down terminal: a normal Ghostty window with its own app_id, kept in
  # the scratchpad. Unlike Ghostty's quick terminal (a layer-shell surface),
  # sway focuses it when shown, it stays below waybar, and clicking another
  # window works as usual. Each time it is shown it is fitted to the focused
  # workspace, so it follows between outputs of different sizes: 40% tall, at
  # the top, full width but at most dropdownMaxWidth px, centered (the 5120 px
  # wide CRG9 would otherwise get a 5120x576 strip).
  dropdownId = "ghostty.dropdown";
  dropdownMaxWidth = 2560;
  # Gap to the workspace edges, so it reads as floating over the tiled windows
  dropdownMargin = {
    x = 32;
    y = 16;
  };
  dropdown = pkgs.writeShellApplication {
    name = "ghostty-dropdown";
    runtimeInputs = [
      pkgs.jq
      config.wayland.windowManager.sway.package
    ];
    text = ''
      win() { swaymsg -t get_tree | jq -e ".. | objects | select(.app_id? == \"${dropdownId}\") | $1" > /dev/null; }

      if ! win '.'; then
        # A lighter background and inner padding set it apart from the
        # terminals underneath; regular Ghostty windows are not affected.
        ${config.programs.ghostty.package}/bin/ghostty --class=${dropdownId} \
          --background=${p.hover} --window-padding-x=12 --window-padding-y=8 \
          > /dev/null 2>&1 &
        # The window rule sends it straight to the scratchpad; wait for it.
        for _ in $(seq 50); do win '.' && break; sleep 0.1; done
      elif win 'select((.scratchpad_state // "none") == "none")'; then
        # Taken out of the scratchpad (for example tiled with Mod+f): put it
        # back, or `scratchpad show` below fails and the key does nothing.
        swaymsg -q '[app_id="${dropdownId}"] floating enable, move scratchpad'
      fi

      swaymsg -q '[app_id="${dropdownId}"] scratchpad show'

      if win 'select(.visible)'; then
        read -r w h x < <(swaymsg -t get_workspaces | jq -r '.[] | select(.focused).rect
          | ([.width - 2 * ${toString dropdownMargin.x}, ${toString dropdownMaxWidth}] | min) as $w
          | "\($w) \(.height * 40 / 100 | floor) \((.width - $w) / 2 | floor)"')
        swaymsg -q "[app_id=\"${dropdownId}\"] resize set $w px $h px, move position $x px ${toString dropdownMargin.y} px"
      fi
    '';
  };

  # Scratchpad limited to windows the user stored with Mod+Shift+minus. The
  # drop-down terminal also lives in the scratchpad, and a plain
  # `scratchpad show` cycles through every scratchpad window, so Mod+minus
  # alternated between it and the stored windows. Stored windows get a mark
  # scratch_<n> (sway marks are unique, so each one needs its own number) and
  # Mod+minus only looks at those.
  scratchRuntime = [
    pkgs.jq
    pkgs.gawk
    pkgs.gnugrep
    config.wayland.windowManager.sway.package
  ];
  scratchStore = pkgs.writeShellApplication {
    name = "sway-scratch-store";
    runtimeInputs = scratchRuntime;
    text = ''
      # A window stored before keeps its mark; give the rest the lowest free number
      if swaymsg -t get_tree | jq -e '.. | objects | select(.focused? == true)
           | any(.marks[]?; startswith("scratch_"))' > /dev/null; then
        swaymsg -q 'move scratchpad'
        exit 0
      fi
      marks=$(swaymsg -t get_marks | jq -r '.[]')
      n=1
      while grep -qx "scratch_$n" <<< "$marks"; do n=$((n + 1)); done
      swaymsg -q "mark --add scratch_$n, move scratchpad"
    '';
  };
  scratchShow = pkgs.writeShellApplication {
    name = "sway-scratch-show";
    runtimeInputs = scratchRuntime;
    text = ''
      state="''${XDG_RUNTIME_DIR:-/tmp}/sway-scratch-last"
      ws=$(swaymsg -t get_workspaces | jq -r '.[] | select(.focused).name')
      # "<n> <con_id> <1 if on the focused workspace>" for every marked window
      # still in the scratchpad (hidden ones sit in the __i3_scratch workspace)
      list=$(swaymsg -t get_tree | jq -r --arg ws "$ws" '
        .. | objects | select(.type? == "workspace") | .name as $name
        | .. | objects | select((.scratchpad_state // "none") != "none")
        | (.marks[]? | select(startswith("scratch_")) | ltrimstr("scratch_")) as $n
        | "\($n) \(.id) \(if $name == $ws then 1 else 0 end)"' | sort -n)
      [ -n "$list" ] || exit 0

      # One is showing here: hide it, like a plain `scratchpad show` does
      here=$(awk '$3 == 1 { print $2 }' <<< "$list")
      if [ -n "$here" ]; then
        for id in $here; do swaymsg -q "[con_id=$id] scratchpad show"; done
        exit 0
      fi

      # Otherwise show the next one after the last shown, wrapping around
      last=$(cat "$state" 2> /dev/null || echo 0)
      read -r n id < <(awk -v l="$last" '$1 > l { print $1, $2; f = 1; exit }
        END { if (!f) print "" }' <<< "$list")
      [ -n "''${id:-}" ] || read -r n id _ <<< "$(head -n 1 <<< "$list")"
      echo "$n" > "$state"
      swaymsg -q "[con_id=$id] scratchpad show"
    '';
  };

  # External monitor brightness over DDC/CI (brightnessctl only reaches the
  # laptop panel). How it copes with slow and flaky DDC links is explained at
  # the top of the script.
  monitorBrightness = pkgs.writeShellApplication {
    name = "monitor-brightness";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.ddcutil
      pkgs.findutils
      pkgs.gawk
      pkgs.libnotify
      pkgs.util-linux
    ];
    text = builtins.readFile ./monitor-brightness.sh;
  };
in
{
  options.sway = {
    enable = lib.mkEnableOption "Enables Sway";

    swaylock.enable = lib.mkEnableOption "Enables swaylock screen locker" // {
      default = true;
    };

    swayidle = {
      enable = lib.mkEnableOption "Enables swayidle idle management";
      lockTimeout = lib.mkOption {
        type = lib.types.int;
        default = 1800;
        description = "Seconds of inactivity before swaylock runs.";
      };
      displayOffTimeout = lib.mkOption {
        type = lib.types.int;
        default = 600;
        description = "Seconds of inactivity before outputs are powered off.";
      };
    };

    inhibitIdleWhileMicInUse =
      lib.mkEnableOption ''
        no idle (no screen lock, no screen off) while any app records from the
        microphone, for example a Google Meet call in the browser
      ''
      // {
        default = true;
      };

    wallpapers = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Directory of wallpaper images. Nix copies it to the store, making it
        deterministic and shared across machines via git. wpaperd rotates through
        all images in the directory. Set per-host in home.nix, e.g.:
          sway.wallpapers = ../../assets/wallpapers;
      '';
    };
  };

  config = lib.mkIf config.sway.enable {
    home.sessionVariables.XDG_CURRENT_DESKTOP = "sway";

    xdg.dataFile."applications/wdisplays.desktop".text = ''
      [Desktop Entry]
      Name=wdisplays
      Comment=Wayland display configurator
      Exec=${pkgs.wdisplays}/bin/wdisplays
      Icon=preferences-desktop-display
      Type=Application
      Categories=Settings;HardwareSettings;
    '';

    home.packages = with pkgs; [
      brightnessctl
      ddcutil
      playerctl
    ];

    wayland.windowManager.sway = {
      enable = true;
      xwayland = true;

      # No primary selection: selecting text does not copy it and
      # middle-click does not paste. Only explicit copy (Ctrl+C) fills the
      # clipboard. Top-level, config-only command: it takes effect on the
      # next sway start, not on reload.
      extraConfig = ''
        primary_selection disabled
      '';

      config = rec {
        modifier = "Mod4";
        terminal = "${config.programs.ghostty.package}/bin/ghostty";

        # Start on workspace 1.
        # Sway names the first workspace after the first workspace binding in its config file.
        # Home Manager sorts the bindings, so without this Mod+0 comes first and the session starts on 10.
        # The value must match the command of the Mod+1 binding exactly.
        defaultWorkspace = "workspace number 1";

        # Disable the built-in swaybar — we use waybar
        bars = [ ];

        # Absolute store paths are required here: on non-NixOS (Ubuntu), GDM
        # does not source ~/.bashrc so sway's PATH lacks ~/.nix-profile/bin.
        # Bare command names like "nm-applet" or "waybar" would silently fail.
        startup = [
          { command = "${pkgs.networkmanagerapplet}/bin/nm-applet --indicator"; }
        ];
        # nm-applet lives in the waybar tray and is the actual Wi-Fi picker
        # (lists nearby networks, connects, prompts for passwords) — the
        # waybar network module is just a status readout, and
        # nm-connection-editor is still there for editing/deleting profiles.
        # wpaperd runs as a systemd user service.

        # ----------------------------------------------------------
        # Floating window rules: GUI tools opened from waybar float
        # at a fixed size; sway centers them on the focused output.
        # ----------------------------------------------------------
        window.commands = [
          # Don't idle (screen off / lock) while something is fullscreen,
          # e.g. a video in the browser.
          {
            criteria.app_id = ".*";
            command = "inhibit_idle fullscreen";
          }
          {
            criteria.class = ".*";
            command = "inhibit_idle fullscreen";
          }
          {
            # Drop-down terminal starts hidden; ghostty-dropdown shows and sizes it
            criteria.app_id = dropdownId;
            command = "floating enable, move scratchpad";
          }
          {
            criteria = {
              app_id = "com.saivert.pwvucontrol";
            };
            command = "floating enable, resize set 900 750";
          }
          {
            criteria = {
              app_id = "io.github.kaii_lb.Overskride";
            };
            command = "floating enable, resize set 750 800";
          }
          {
            criteria = {
              app_id = "nm-connection-editor";
            };
            command = "floating enable, resize set 850 650";
          }
        ];

        input = {
          "type:keyboard" = {
            xkb_layout = "us";
            # altgr-intl: US layout where Right Alt acts as AltGr — Right Alt+a/e/i/o/u/n → á/é/í/ó/ú/ñ
            xkb_variant = "altgr-intl";
            xkb_options = "ctrl:nocaps,shift:both_capslock";
          };
          "type:pointer" = {
            accel_profile = "flat";
          };
          "type:touchpad" = {
            tap = "enabled";
            natural_scroll = "enabled";
            dwt = "enabled"; # disable-while-typing
            accel_profile = "flat";
          };
        };

        floating = {
          inherit modifier;
          border = 2;
          titlebar = false;
          criteria = [
            # Every Steam window floats (friends, chat, special offers, settings, dialogs) except the main one, its small mode and Big Picture.
            # Listing those three is sturdier than listing the rest: "Steam" is the main title in almost every language, and the dialogs are translated.
            # The final ".+" skips windows that have no title yet: sway checks again when the title arrives, but it never undoes a float.
            # The anchors matter: games have the class steam_app_<id>, and other programs can have "Steam" in the title.
            {
              class = "^[Ss]team$";
              title = "^(?!Steam$|Steam Games List$|.*Big.Picture).+";
            }
            # Dialogs and popups float instead of tiling (file pickers,
            # "save as", browser popups); common in shared sway configs.
            { window_role = "pop-up"; }
            { window_role = "dialog"; }
            { window_type = "dialog"; }
            {
              title = "^(Open File|Open Files|Open Folder|Save File|Save As|Abrir archivo|Abrir carpeta|Guardar archivo|Guardar como)$";
            }
            { app_id = "xdg-desktop-portal-gtk"; }
          ];
        };

        # ----------------------------------------------------------
        # Look: gruvbox dark, thin borders instead of title bars,
        # small gaps. Title bars still show in tabbed/stacked layouts.
        # ----------------------------------------------------------
        window.border = 2;
        window.titlebar = false;
        window.hideEdgeBorders = "smart";
        gaps = {
          inner = 8;
          outer = 2;
          smartBorders = "on";
        };
        fonts = {
          names = [ "JetBrainsMono Nerd Font" ];
          style = "Bold";
          size = 10.0;
        };
        colors =
          let
            c = border: background: text: indicator: {
              inherit
                border
                background
                text
                indicator
                ;
              childBorder = border;
            };
          in
          {
            focused = c "${p.yellow}" "${p.yellow}" "${p.base}" "${p.orange}";
            focusedInactive = c "${p.border}" "${p.hover}" "${p.text}" "${p.border}";
            unfocused = c "${p.hover}" "${p.surface}" "${p.dim}" "${p.hover}";
            urgent = c "${p.red}" "${p.red}" "${p.base}" "${p.red}";
            placeholder = c "${p.surface}" "${p.base}" "${p.text}" "${p.surface}";
            background = "${p.base}";
          };

        focus.followMouse = false;

        keybindings = lib.mkOptionDefault {
          # Launch programs
          "${modifier}+Return" = "exec ${config.programs.ghostty.package}/bin/ghostty +new-window";
          # Drop-down terminal from the top of the screen (ghostty-dropdown above)
          "${modifier}+grave" = "exec ${lib.getExe dropdown}";
          "${modifier}+space" = "exec ${pkgs.rofi}/bin/rofi -show drun";
          "${modifier}+y" = "exec ${config.programs.ghostty.package}/bin/ghostty -e yazi";
          # Fullscreen the focused window, whatever the app. Sway eats the key,
          # so apps never see F11 themselves.
          "F11" = "fullscreen toggle";

          # Kill window
          "${modifier}+q" = "kill";

          # Focus (vim-style)
          "${modifier}+h" = "focus left";
          "${modifier}+j" = "focus down";
          "${modifier}+k" = "focus up";
          "${modifier}+l" = "focus right";
          # Undo Mod+a (focus parent): back down one level. Sway has no default key.
          "${modifier}+Shift+a" = "focus child";

          # Move windows (vim-style)
          "${modifier}+Shift+h" = "move left";
          "${modifier}+Shift+j" = "move down";
          "${modifier}+Shift+k" = "move up";
          "${modifier}+Shift+l" = "move right";

          # Floating toggle
          "${modifier}+f" = "floating toggle";
          # Switch focus between tiled and floating windows. Sway's default for
          # this is Mod+space (taken by rofi above); this key was a duplicate
          # of Mod+f.
          "${modifier}+Shift+space" = "focus mode_toggle";

          # Scratchpad without the drop-down terminal (scratchShow above)
          "${modifier}+Shift+minus" = "exec ${lib.getExe scratchStore}";
          "${modifier}+minus" = "exec ${lib.getExe scratchShow}";

          # Workspaces
          "${modifier}+Tab" = "workspace back_and_forth";
          "${modifier}+1" = "workspace number 1";
          "${modifier}+2" = "workspace number 2";
          "${modifier}+3" = "workspace number 3";
          "${modifier}+4" = "workspace number 4";
          "${modifier}+5" = "workspace number 5";
          "${modifier}+6" = "workspace number 6";
          "${modifier}+7" = "workspace number 7";
          "${modifier}+8" = "workspace number 8";
          "${modifier}+9" = "workspace number 9";
          "${modifier}+0" = "workspace number 10";

          # Move container to workspace
          "${modifier}+Shift+1" = "move container to workspace number 1";
          "${modifier}+Shift+2" = "move container to workspace number 2";
          "${modifier}+Shift+3" = "move container to workspace number 3";
          "${modifier}+Shift+4" = "move container to workspace number 4";
          "${modifier}+Shift+5" = "move container to workspace number 5";
          "${modifier}+Shift+6" = "move container to workspace number 6";
          "${modifier}+Shift+7" = "move container to workspace number 7";
          "${modifier}+Shift+8" = "move container to workspace number 8";
          "${modifier}+Shift+9" = "move container to workspace number 9";
          "${modifier}+Shift+0" = "move container to workspace number 10";

          # Screenshot
          "${modifier}+Shift+s" = "exec screenshotin";

          # Media keys use --locked so they keep working while Veila (or any
          # ext-session-lock locker) holds the screen. osd.nix overrides the
          # same keys, so it must use the same "--locked ..." names.
          # Volume
          "--locked XF86AudioRaiseVolume" = "exec wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+";
          "--locked XF86AudioLowerVolume" = "exec wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%-";
          "--locked XF86AudioMute" = "exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          # Toggles mic mute in PipeWire (wpctl), then syncs the ThinkPad mic mute LED
          # at /sys/class/leds/platform::micmute/brightness. Requires:
          #   1. thinkpad_acpi kernel module loaded (hosts/thinkpad/configuration.nix)
          #   2. udev rule chgrp+chmod on the LED sysfs for the video group (hosts/thinkpad/configuration.nix)
          "--locked XF86AudioMicMute" =
            "exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle && wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED && echo 1 > /sys/class/leds/platform::micmute/brightness || echo 0 > /sys/class/leds/platform::micmute/brightness";

          # Screen brightness
          "--locked XF86MonBrightnessUp" = "exec brightnessctl s 5%+";
          "--locked XF86MonBrightnessDown" = "exec brightnessctl s 5%-";
          # External monitors (DDC/CI). On the Keychron, Fn+F5/F6 are remapped
          # to F15/F16 in launcher.keychron.com. xkb gives those keys the
          # keysyms XF86Launch6/XF86Launch7, so a bindsym on F15/F16 never fires
          # (<FK15>/<FK16> in
          # https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/blob/master/symbols/inet).
          "XF86Launch6" = "exec ${lib.getExe monitorBrightness} down";
          "XF86Launch7" = "exec ${lib.getExe monitorBrightness} up";

          # Media control
          "--locked XF86AudioPlay" = "exec playerctl play-pause";
          "--locked XF86AudioPause" = "exec playerctl play-pause";
          "--locked XF86AudioNext" = "exec playerctl next";
          "--locked XF86AudioPrev" = "exec playerctl previous";

          # Resize mode
          "${modifier}+r" = "mode resize";
        };

        modes.resize = {
          "h" = "resize shrink width 3 ppt";
          "j" = "resize grow height 3 ppt";
          "k" = "resize shrink height 3 ppt";
          "l" = "resize grow width 3 ppt";
          "Escape" = "mode default";
          "Return" = "mode default";
          "${modifier}+r" = "mode default";
        };
      };
    };

    services.wpaperd = lib.mkIf (config.sway.wallpapers != null) {
      enable = true;
      settings.any = {
        path = "${config.sway.wallpapers}";
        duration = "30m";
        sorting = "random";
      };
    };

    programs.swaylock = lib.mkIf config.sway.swaylock.enable {
      enable = true;
      settings = {
        color = "000000";
        show-failed-attempts = true;
      };
    };

    services.swayidle = lib.mkIf config.sway.swayidle.enable {
      enable = true;
      timeouts =
        lib.optional config.sway.swaylock.enable {
          timeout = config.sway.swayidle.lockTimeout;
          command = "${pkgs.swaylock}/bin/swaylock -f";
        }
        ++ [
          {
            timeout = config.sway.swayidle.displayOffTimeout;
            command = ''${pkgs.sway}/bin/swaymsg "output * power off"'';
            resumeCommand = ''${pkgs.sway}/bin/swaymsg "output * power on"'';
          }
        ];

      # If swaylock is enabled, we should lock before sleep
      events = lib.mkIf config.sway.swaylock.enable {
        before-sleep = "${pkgs.swaylock}/bin/swaylock -f";
      };
    };

    # Browsers don't ask for an idle inhibitor during a call (Firefox in
    # Google Meet doesn't), so Veila locked mid-meeting. This watches the
    # microphone instead: while a capture stream runs, every window gets
    # `inhibit_idle open`; when it stops, they go back to the `fullscreen`
    # mode set by the for_window rules above.
    # A separate inhibitor process (wlinhibit, sway-audio-idle-inhibit in
    # normal mode) does not work: sway 1.12 ignores inhibitors whose surface
    # is not a window.
    systemd.user.services.mic-idle-inhibit = lib.mkIf config.sway.inhibitIdleWhileMicInUse {
      Unit = {
        Description = "Inhibit idle while the microphone is in use";
        PartOf = [ "sway-session.target" ];
        After = [ "sway-session.target" ];
      };
      Service = {
        ExecStart = lib.getExe (
          pkgs.writeShellApplication {
            name = "mic-idle-inhibit";
            runtimeInputs = [
              pkgs.sway
              pkgs.sway-audio-idle-inhibit
            ];
            # --dry-print-source prints RUNNING / NOT RUNNING on every change
            # of the capture streams, without inhibiting anything itself.
            text = ''
              sway-audio-idle-inhibit --dry-print-source | while read -r state; do
                if [ "$state" = RUNNING ]; then
                  swaymsg -q '[all] inhibit_idle open'
                else
                  swaymsg -q '[all] inhibit_idle fullscreen'
                fi
              done
            '';
          }
        );
        ExecStopPost = "-${pkgs.sway}/bin/swaymsg -q '[all] inhibit_idle fullscreen'";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "sway-session.target" ];
    };
  };
}
