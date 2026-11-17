{
  lib,
  config,
  pkgs,
  ...
}:
let
  p = config.theme.palette;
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
            { class = "steam"; }
            { class = "Steam"; }
            { title = "Steam"; }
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
          "${modifier}+space" = "exec ${pkgs.rofi}/bin/rofi -show drun";
          "XF86Assistant" = "exec ${pkgs.rofi}/bin/rofi -show drun"; # Copilot key
          "${modifier}+y" = "exec ${config.programs.ghostty.package}/bin/ghostty -e yazi";

          # Kill window
          "${modifier}+q" = "kill";

          # Focus (vim-style)
          "${modifier}+h" = "focus left";
          "${modifier}+j" = "focus down";
          "${modifier}+k" = "focus up";
          "${modifier}+l" = "focus right";

          # Move windows (vim-style)
          "${modifier}+Shift+h" = "move left";
          "${modifier}+Shift+j" = "move down";
          "${modifier}+Shift+k" = "move up";
          "${modifier}+Shift+l" = "move right";

          # Floating toggle
          "${modifier}+f" = "floating toggle";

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

          # Volume
          "XF86AudioRaiseVolume" = "exec wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+";
          "XF86AudioLowerVolume" = "exec wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%-";
          "XF86AudioMute" = "exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          # Toggles mic mute in PipeWire (wpctl), then syncs the ThinkPad mic mute LED
          # at /sys/class/leds/platform::micmute/brightness. Requires:
          #   1. thinkpad_acpi kernel module loaded (hosts/thinkpad/configuration.nix)
          #   2. udev rule chgrp+chmod on the LED sysfs for the video group (hosts/thinkpad/configuration.nix)
          "XF86AudioMicMute" =
            "exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle && wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED && echo 1 > /sys/class/leds/platform::micmute/brightness || echo 0 > /sys/class/leds/platform::micmute/brightness";

          # Screen brightness
          "XF86MonBrightnessUp" = "exec brightnessctl s 5%+";
          "XF86MonBrightnessDown" = "exec brightnessctl s 5%-";

          # Media control
          "XF86AudioPlay" = "exec playerctl play-pause";
          "XF86AudioPause" = "exec playerctl play-pause";
          "XF86AudioNext" = "exec playerctl next";
          "XF86AudioPrev" = "exec playerctl previous";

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
  };
}
