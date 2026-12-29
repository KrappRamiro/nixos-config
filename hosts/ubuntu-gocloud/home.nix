{
  lib,
  pkgs,
  inputs,
  config,
  ...
}:
{
  home.stateVersion = "25.05";

  home.packages = [
    # Same dashboard as the NixOS hosts (flake.nix).
    (inputs.krappvim.packages.${pkgs.stdenv.hostPlatform.system}.default.wrap {
      settings.dashboard.preset = "advanced";
    })
    # Flatpak, for the few apps with no Linux build in nixpkgs (Notion's official app).
    # Apps go in per user (`flatpak --user install`), so no root is needed.
    # Its sandbox uses the Nix store's bwrap, which the nix-bwrap AppArmor profile allows (README).
    pkgs.flatpak
  ];

  # On non-NixOS (Ubuntu), this adds ~/.nix-profile/share to XDG_DATA_DIRS
  # via ~/.profile so launchers can find .desktop files installed by HM.
  # nixGL wraps GUI apps with the system's OpenGL/Vulkan libraries so they
  # can get a GL context (ghostty, etc. fail without this on non-NixOS).
  targets.genericLinux = {
    enable = true;
    nixGL = {
      packages = inputs.nixgl.packages;
      defaultWrapper = "mesa";
    };
  };

  # GTK 4 apps (swaync popups among them) read font settings from Ubuntu's
  # settings portal, not ~/.config/gtk-4.0/settings.ini. Ubuntu's default
  # "automatic" rendering turns hinting off, which looks blurry on this
  # unscaled 1920x1200 panel; manual uses the hinting and subpixel values.
  dconf.settings."org/gnome/desktop/interface" = {
    font-rendering = "manual";
    font-antialiasing = "rgba";
    font-hinting = "slight";
  };

  programs = {
    ghostty.package = config.lib.nixGL.wrap pkgs.ghostty;

    firefox = {
      package = config.lib.nixGL.wrap pkgs.firefox;

      languagePacks = [
        "es-AR"
        "en-US"
      ];

      profiles.gocloud = {
        id = 0;
        isDefault = true;
        extensions.packages = [
          pkgs.nur.repos.rycee.firefox-addons.passbolt
          pkgs.nur.repos.rycee.firefox-addons.granted
        ];
        settings = {
          "browser.startup.page" = 3; # 0=blank, 1=homepage, 3=última sesión
        };
      };
    };

    # Kiro IDE. The Electron build needs nixGL for GL on non-NixOS.
    # Chromium flags go on the command line: argv.json's "no-sandbox" is not
    # read by Chromium, so the wrapper adds --no-sandbox (the SUID sandbox can't
    # be set up on the read-only Nix store). --password-store stops Electron
    # from asking for an encryption choice, since sway isn't a desktop it knows.
    kiro.package = config.lib.nixGL.wrap (
      pkgs.symlinkJoin {
        name = "kiro";
        paths = [ pkgs.kiro ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          rm $out/bin/kiro
          makeWrapper ${pkgs.kiro}/bin/kiro $out/bin/kiro \
            --add-flags "--no-sandbox --password-store=gnome-libsecret"
        '';
      }
    );
  };
  wayland.windowManager.sway.package = config.lib.nixGL.wrap pkgs.sway;
  services.wpaperd.package = config.lib.nixGL.wrap pkgs.wpaperd;

  imports = [ ../../modules/home ];

  # CLI
  gh.enable = true;
  glab.enable = true;
  git.enable = true;
  k8s.enable = true;
  monitoring.enable = true;
  networking.enable = true;
  systools.enable = true;
  useful.enable = true;
  grip.enable = true;
  zsh.enable = true;
  eza.enable = true;
  tealdeer.enable = true;
  docker.enable = true;
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  google-cloud.enable = true;
  claude = {
    enable = true;
    autoUpdate.enable = true;
    # This laptop runs ESET Endpoint Antivirus: load its diagnosis skill
    esetAntivirus.enable = true;
    # Most sessions here are claude-work: bill the claude-mem observer to
    # that login, not to claude-personal
    mem.observerConfigDir = "~/.claude-work";
    # Log in to the personal account with the snap Firefox. claude-work keeps the default browser, the Nix Firefox
    personalAccount.browser = "/snap/bin/firefox";
  };
  # claude-local: Claude Code against the LLMs served by desktop (on the home
  # LAN). Copy desktop's /var/lib/llama-models/api-key to
  # ~/.config/local-llm/api-key first.
  localLlm = {
    enable = true;
    url = "http://192.168.1.47:8091";
    # Commands only: Claude sessions here do not hand work to the local model
    delegateRule.enable = false;
  };
  kiro-cli.enable = true;
  yazi.enable = true;

  # GUI
  steam = {
    enable = true;
    flatpak.enable = true;
  };
  slack.enable = true;
  alacritty.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  tidal = {
    enable = true;
    noSandbox = true;
    package = config.lib.nixGL.wrap pkgs.tidal-hifi;
  };
  sone = {
    enable = true;
    package = config.lib.nixGL.wrap pkgs.sone;
  };
  firefox.enable = true;

  xdg = {
    # Ubuntu ships its own Firefox as a snap, and rofi listed both as "Firefox".
    # An entry with the same ID in ~/.local/share/applications wins over the snap's,
    # so this renames the snap one and leaves the Nix Firefox as plain "Firefox".
    desktopEntries.firefox_firefox = {
      name = "Firefox (snap)";
      genericName = "Web Browser";
      exec = "/snap/bin/firefox %u";
      icon = "/snap/firefox/current/default256.png";
      categories = [
        "Network"
        "WebBrowser"
      ];
      settings.StartupWMClass = "firefox_firefox";
    };

    # ESET's GUI ignores the first Activate after it starts (it starts to the tray), so a single launch opens nothing.
    # Activating twice shows the window; when it is already running, the second call does nothing.
    # The D-Bus service that starts egui is under dataFile below.
    desktopEntries."eset.eea" = {
      name = "ESET Endpoint Antivirus";
      exec = "${pkgs.writeShellScript "eset-gui" ''
        ${lib.getExe' pkgs.glib "gapplication"} launch eset.eea
        sleep 1
        ${lib.getExe' pkgs.glib "gapplication"} launch eset.eea
      ''}";
      icon = "/opt/eset/eea/etc/desktop/product-icon.svg";
      categories = [
        "System"
        "Security"
      ];
    };

    # Lets rofi and other launchers find the .desktop files of user Flatpak apps.
    systemDirs.data = [ "${config.home.homeDirectory}/.local/share/flatpak/exports/share" ];

    # Flatpak's D-Bus services start through systemd user units, which Home Manager doesn't link from a package.
    # Without them, org.freedesktop.Flatpak (Notion's in-app updates) fails with "Unit ... not found".
    configFile =
      lib.genAttrs'
        [
          "flatpak-session-helper.service"
          "flatpak-portal.service"
          "flatpak-oci-authenticator.service"
        ]
        (
          unit:
          lib.nameValuePair "systemd/user/${unit}" { source = "${pkgs.flatpak}/lib/systemd/user/${unit}"; }
        )
      // {
        "mimeapps.list".force = true;
      };

    dataFile = {
      "applications/mimeapps.list".force = true;

      # ESET's launcher opens its GUI through D-Bus activation of eset.eea, whose service runs egui_autorestart.sh.
      # That script exits 1 unless a GNOME, Xfce, KDE, MATE or Cinnamon session manager is running, so under sway the GUI never opens.
      # The session bus reads ~/.local/share/dbus-1/services before /usr/share, so this copy starts egui directly.
      # It loses the script's restart-on-crash loop.
      "dbus-1/services/eset.eea.service".text = ''
        [D-BUS Service]
        Name=eset.eea
        Exec=/opt/eset/eea/lib/egui --gapplication-service
      '';

      # Sway runs under nixGL, so every child inherits Mesa paths into /nix/store.
      # Flatpak passes them into the sandbox, where /nix/store doesn't exist: Mesa fails ("MESA-LOADER: failed to open dri") and apps lose the GPU.
      # Unsetting them for all Flatpak apps lets the runtime's own Mesa load.
      # The file is read-only, so `flatpak override --user` without an app ID fails; per-app overrides still work.
      "flatpak/overrides/global" = {
        force = true;
        text = ''
          [Context]
          unset-environment=LIBGL_DRIVERS_PATH;__EGL_VENDOR_LIBRARY_FILENAMES;LIBVA_DRIVERS_PATH;GBM_BACKENDS_PATH;
        '';
      };

      # GDM reads session files from /usr/share/wayland-sessions/ (root-owned),
      # so HM can't write there directly. We generate the file in the user's
      # XDG data dir and the README documents the one-time root symlink.
      # GDM launches the session via /bin/sh (dash), which does NOT source
      # ~/.bashrc. Nix is only configured there, so sway would start with the
      # system default PATH — missing ~/.nix-profile/bin entirely. This means
      # swaymsg (used by HM's sway-session.target wiring), rofi, and any other
      # bare-name exec commands would silently fail.
      #
      # hm-session-vars.sh is the file HM generates with all session variables;
      # it sources nix.sh which adds the Nix profile to PATH. Sourcing it here
      # gives sway (and all its children) the full Nix environment.
      "wayland-sessions/sway.desktop".text = ''
        [Desktop Entry]
        Name=Sway
        Comment=An i3-compatible Wayland compositor
        Exec=/bin/sh -c '. $HOME/.nix-profile/etc/profile.d/hm-session-vars.sh && exec $HOME/.nix-profile/bin/sway'
        Type=Application
        DesktopNames=sway;wlroots
      '';
    };

    # The browser defaults come from modules/home/base.nix.
    mimeApps.defaultApplications = {
      "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
      # Notion's browser login hands back to the app through notion:// links.
      # Home Manager owns mimeapps.list, so Flatpak's own registration never lands: declare it here.
      "x-scheme-handler/notion" = "com.notion.app.desktop.notion.desktop";
      "x-scheme-handler/notion-agents" = "com.notion.app.desktop.notion.desktop";
    };
  };

  # Bluetooth autosuspend fix: add btusb.enable_autosuspend=0 to
  # GRUB_CMDLINE_LINUX_DEFAULT in /etc/default/grub, then run sudo update-grub.
  # GRUB is system-managed so Home Manager can't do this automatically.

  # The internal mic (Realtek ALC257) at source volume 1.0 gets +30 dB
  # "Internal Mic Boost" plus +30 dB "Capture": it clips and hisses. 0.30
  # maps to boost 0 dB and capture +28.5 dB, which sounds clean. Set at
  # every login because Chrome's auto gain control can raise it again.
  systemd.user.services.mic-gain = {
    Unit = {
      Description = "Set the internal mic volume to 0.30";
      After = [ "wireplumber.service" ];
    };
    Service = {
      Type = "oneshot";
      UnsetEnvironment = [ "LD_LIBRARY_PATH" ];
      ExecStart = toString (
        pkgs.writeShellScript "mic-gain" ''
          name=alsa_input.pci-0000_75_00.6.analog-stereo
          for _ in $(seq 30); do
            id=$(${pkgs.pipewire}/bin/pw-dump \
              | ${pkgs.jq}/bin/jq -r --arg n "$name" \
                  '.[] | select(.info.props["node.name"]? == $n) | .id' | head -1)
            if [ -n "$id" ]; then
              exec ${pkgs.wireplumber}/bin/wpctl set-volume "$id" 0.30
            fi
            sleep 1
          done
          echo "mic node $name not found" >&2
          exit 1
        ''
      );
    };
    Install.WantedBy = [ "wireplumber.service" ];
  };

  kiro.enable = true; # the nixGL-wrapped package is set under `programs` above

  fonts.enable = true;
  sway = {
    enable = true;

    # swayidle and swaylock disabled on ubuntu-gocloud (no battery/lid concerns)
    swayidle.enable = false;

    swaylock.enable = false;

    wallpapers = ../../assets/wallpapers;
  };
  voiceFilter.enable = true;
  veila = {
    enable = true;

    wallpaper = ../../assets/veila-lock.jpg;

    avatar = ../../assets/avatar.png;

    weather.enable = true;

    weather.location = "Buenos Aires";
  };

  # `swaymsg -t get_outputs` shows you the possible outputs for your displays
  wayland.windowManager.sway.extraConfig = ''
    exec /bin/sh -c '. $HOME/.profile && systemctl --user import-environment PATH'

    output eDP-1 pos 0    0 res 1920x1200
    output DP-2  pos 1920 0 res 5120x1440 mode 5120x1440@59.977Hz

    workspace 1  output DP-2
    workspace 2  output DP-2
    workspace 3  output DP-2
    workspace 4  output DP-2
    workspace 5  output DP-2
    workspace 6  output DP-2
    workspace 7  output eDP-1
    workspace 8  output eDP-1
    workspace 9  output eDP-1
    workspace 10 output eDP-1

    assign [class="discord"] workspace 7
    assign [class="Slack"]   workspace 8
    assign [app_id="slack"]  workspace 8
    assign [app_id="sone"]   workspace 9

    exec discord
    exec sone
  '';
  waybar.enable = true;
  waybar.battery.enable = true;
  rofi.enable = true;
  swayr.enable = true; # sway window tree in rofi (F13)
  swaync.enable = true; # notification center
  wifiPicker.enable = true; # rofi Wi-Fi list (nm-applet chokes on many networks)
  clipboard.enable = true; # clipboard history (text and images)
  nightLight.enable = true; # warm screen colors after sunset
  nixIndex.enable = true; # comma and "which package has this command"
  osd = {
    enable = true;
    media.backend = "swaync";
  };
  screenshotin.enable = true;
}
