{
  lib,
  pkgs,
  config,
  inputs,
  ...
}:
let
  # Inside a flake, "${./file}" points into the store copy of the whole
  # repository, so any edit anywhere changed this config and the home
  # generation. builtins.path copies just the one file.
  storeFile =
    p:
    builtins.path {
      path = p;
      name = baseNameOf p;
    };
in
{
  options.veila = {
    enable = lib.mkEnableOption "Veila lock screen (Wayland)";

    theme = lib.mkOption {
      type = lib.types.str;
      default = "catppuccin";
      description = ''
        Bundled Veila theme (list them with `veila theme list`). catppuccin is
        a grid of tiles: avatar, clock, keyboard, battery, weather, now
        playing, and clickable suspend/reboot/poweroff buttons.
      '';
    };

    wallpaper = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Path to the wallpaper image for the lock screen background. When null,
        the theme's own background is used (a violet gradient for catppuccin).
      '';
    };

    wallpaperEffects = {
      blur = lib.mkOption {
        type = lib.types.ints.between 0 100;
        default = 8;
        description = "Blur applied to the wallpaper, so the tiles stand out.";
      };

      dim = lib.mkOption {
        type = lib.types.ints.between 0 100;
        default = 30;
        description = "How much the wallpaper is darkened (percent).";
      };

      tint = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        # 59 hex = 35% alpha: tints the photo with the theme's lilac accent.
        default = "${config.theme.palette.mauve}59";
        defaultText = lib.literalExpression ''"''${config.theme.palette.mauve}59"'';
        description = "Color (#RRGGBBAA) laid over the wallpaper, or null for none.";
      };
    };

    avatar = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Path to the avatar image shown on the lock screen.";
    };

    weather = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable the weather widget on the lock screen.";
      };

      location = lib.mkOption {
        type = lib.types.str;
        default = "Buenos Aires";
        description = "Place name for weather lookup.";
      };

      unit = lib.mkOption {
        type = lib.types.enum [
          "celsius"
          "fahrenheit"
        ];
        default = "celsius";
        description = "Temperature unit for the weather widget.";
      };
    };

    nowPlaying.excludePlayers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # Firefox publishes every tab that plays sound over MPRIS, Telegram Web
      # included, so its chat title showed up as the song on the lock screen.
      default = [ "firefox" ];
      description = ''
        MPRIS players the now playing tile ignores, matched by bus name,
        identity or desktop entry (case-insensitive). List them with
        `playerctl -l`.
      '';
    };

    idleLock = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to lock the screen automatically after inactivity (see lockAfter).";
    };

    lockAfter = lib.mkOption {
      type = lib.types.int;
      default = 300;
      description = "Seconds of inactivity before the screen locks.";
    };

    lockBeforeSleep = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to lock the screen before the system suspends.";
    };

    lockOnLidClose = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to lock the screen when the laptop lid is closed.
        This works even if an external monitor is connected and the system
        does not suspend (e.g. logind HandleLidSwitchExternalPower=ignore).
        Uses Sway's bindswitch directive.
      '';
    };

    handleLidSwitchExternalPower = lib.mkOption {
      type = lib.types.enum [
        "suspend"
        "hibernate"
        "poweroff"
        "lock"
        "ignore"
      ];
      default = "lock";
      description = ''
        What logind should do when the lid is closed while external power
        is connected (i.e. docked with HDMI). This is a system-level setting:
        - On NixOS: set via services.logind.settings.Login.HandleLidSwitchExternalPower
          in configuration.nix. See the veila-logind snippet in the host's configuration.nix.
        - On non-NixOS (ubuntu-gocloud): set HandleLidSwitchExternalPower= in
          /etc/systemd/logind.conf and restart systemd-logind.

        "lock" means logind sends a Lock signal (which Veila's idle service picks up).
        "ignore" means logind does nothing (but Sway's bindswitch still fires veila lock).
        "suspend" is the default systemd behavior — system suspends on lid close.
      '';
    };
  };

  imports = [
    inputs.veila.homeModules.default
  ];

  config = lib.mkIf config.veila.enable {
    programs.veila = {
      enable = true;
      # Local patch: players like Sone (TIDAL) publish the album art as an
      # https:// URL, which upstream Veila ignores. The patch downloads it to
      # ~/.cache/veila/artwork so the now playing tile shows the cover.
      package = inputs.veila.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ../../../pkgs/veila-remote-artwork.patch ];
      });
      service.enable = true;
      settings = {
        inherit (config.veila) theme;
        now_playing.exclude_players = config.veila.nowPlaying.excludePlayers;
      }
      // lib.optionalAttrs (config.veila.wallpaper != null) {
        background = {
          mode = "file";
          path = "${storeFile config.veila.wallpaper}";
          blur_strength = config.veila.wallpaperEffects.blur;
          dim_strength = config.veila.wallpaperEffects.dim;
        }
        // lib.optionalAttrs (config.veila.wallpaperEffects.tint != null) {
          inherit (config.veila.wallpaperEffects) tint;
        };
      }
      // lib.optionalAttrs (config.veila.avatar != null) {
        visuals = {
          avatar = {
            image_path = "${storeFile config.veila.avatar}";
          };
        };
      }
      // lib.optionalAttrs config.veila.weather.enable {
        weather = {
          enabled = true;
          location = config.veila.weather.location;
          unit = config.veila.weather.unit;
        };
      };
      idle = {
        enable = config.veila.idleLock;
        lockAfter = config.veila.lockAfter;
        lockBeforeSleep = config.veila.lockBeforeSleep;
      };
    };

    # Keybinding: Mod+Escape to lock
    wayland.windowManager.sway.config.keybindings = lib.mkOptionDefault {
      "Mod4+Escape" = "exec veila lock";
    };

    # Lock on lid close via Sway's bindswitch (works even with external
    # monitors connected, regardless of logind's HandleLidSwitch* settings)
    wayland.windowManager.sway.extraConfig = lib.mkIf config.veila.lockOnLidClose ''
      bindswitch --reload --locked lid:on exec veila lock
    '';

    # --- Non-NixOS PAM workaround ---
    # Veila's Nix-built pam_unix.so expects /run/wrappers/bin/unix_chkpwd
    # (the NixOS setuid wrapper). On non-NixOS (Ubuntu), this path doesn't
    # exist — the equivalent lives at /usr/sbin/unix_chkpwd.
    #
    # Two problems on Ubuntu:
    #   1. /run is mounted nosuid — a direct copy there can't be setuid.
    #   2. The Nix pam_unix.so only ships basic modules — pam_sss.so (used in
    #      Ubuntu's common-auth) is missing, so the PAM config must be
    #      self-contained using only Nix-available modules.
    #
    # The fix:
    #   - Copy unix_chkpwd to /usr/local/lib/nix-pam-wrappers/ (root filesystem,
    #     suid-allowed) with setuid bit. This persists across reboots.
    #   - Symlink /run/wrappers/bin/unix_chkpwd -> the above copy via tmpfiles
    #     (recreated each boot since /run is ephemeral). execve resolves the
    #     symlink and checks suid on the TARGET's filesystem, not the symlink's.
    #   - Use a self-contained /etc/pam.d/veila that only references
    #     pam_unix.so (available in the Nix store).
    #
    # Home Manager generates a setup script (requires one-time sudo).
    # On NixOS hosts this is harmless — the paths already exist via
    # security.wrappers and security.pam.services.veila.
    home.file.".config/veila/pam-fix/setup.sh" = {
      executable = true;
      text = ''
        #!/usr/bin/env bash
        # One-time setup: install PAM workaround for Veila on non-NixOS.
        # Run with: sudo ~/.config/veila/pam-fix/setup.sh
        set -euo pipefail

        # Resolve the real user's home (sudo sets HOME=/root)
        REAL_HOME="$(getent passwd "''${SUDO_USER:-$USER}" | cut -d: -f6)"
        PAM_DST="/etc/pam.d/veila"
        WRAPPER_DIR="/usr/local/lib/nix-pam-wrappers"
        TMPFILES_DST="/etc/tmpfiles.d/nix-pam-wrappers.conf"

        echo "=== Veila PAM fix for non-NixOS (Ubuntu) ==="
        echo ""

        # Clean up old broken units from previous attempts
        for old in veila-pam-wrappers.mount veila-pam-wrappers-copy.service \
                   run-wrappers.mount run-wrappers-copy.service; do
          if [ -f "/etc/systemd/system/$old" ]; then
            systemctl disable --now "$old" 2>/dev/null || true
            rm -f "/etc/systemd/system/$old"
            echo "[CLEANUP] Removed old $old"
          fi
        done
        if systemctl is-active --quiet run-wrappers.mount 2>/dev/null; then
          systemctl stop run-wrappers.mount 2>/dev/null || true
        fi
        systemctl daemon-reload 2>/dev/null || true

        # 1. Copy unix_chkpwd to a suid-capable filesystem (root fs, persists)
        mkdir -p "$WRAPPER_DIR"
        cp /usr/sbin/unix_chkpwd "$WRAPPER_DIR/unix_chkpwd"
        chown root:root "$WRAPPER_DIR/unix_chkpwd"
        chmod 4755 "$WRAPPER_DIR/unix_chkpwd"
        echo "[OK] Copied unix_chkpwd to $WRAPPER_DIR (setuid, persistent)"

        # 2. Create tmpfiles rule for the /run/wrappers symlink (ephemeral, recreated at boot)
        cat > "$TMPFILES_DST" << EOF
        # Veila PAM workaround: Nix pam_unix.so expects /run/wrappers/bin/unix_chkpwd.
        # Symlink to the setuid copy on the root filesystem.
        d /run/wrappers/bin 0755 root root -
        L+ /run/wrappers/bin/unix_chkpwd - - - - $WRAPPER_DIR/unix_chkpwd
        EOF
        echo "[OK] Installed $TMPFILES_DST"

        # 3. Apply tmpfiles immediately
        systemd-tmpfiles --create "$TMPFILES_DST"
        echo "[OK] Created /run/wrappers/bin/unix_chkpwd symlink"

        # 4. Verify: target must be setuid and symlink must resolve
        if [ -u "$WRAPPER_DIR/unix_chkpwd" ] && [ -x /run/wrappers/bin/unix_chkpwd ]; then
          echo "[OK] Verification passed"
        else
          echo "[ERROR] Verification failed"
          ls -la "$WRAPPER_DIR/unix_chkpwd" /run/wrappers/bin/unix_chkpwd 2>&1
          exit 1
        fi

        # 5. Install self-contained PAM service (only uses Nix-available modules)
        cat > "$PAM_DST" << 'EOF'
        #%PAM-1.0
        # Self-contained config for Veila on non-NixOS.
        # Only references modules available in the Nix store's PAM.
        auth      required  pam_unix.so nullok try_first_pass
        auth      optional  pam_permit.so
        account   required  pam_unix.so
        session   required  pam_unix.so
        EOF
        echo "[OK] Installed $PAM_DST"

        echo ""
        echo "Done. Test with: veila lock"
      '';
    };
  };
}
