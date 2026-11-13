{
  pkgs,
  inputs,
  config,
  ...
}:
{
  home.username = "krapp";
  home.homeDirectory = "/home/krapp";
  home.stateVersion = "25.05";

  home.packages = [
    inputs.krappvim.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  home.sessionVariables = {
    EDITOR = "kvim";
    NIXOS_OZONE_WL = "1";
  };

  programs.home-manager.enable = true;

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

  programs.ghostty.package = config.lib.nixGL.wrap pkgs.ghostty;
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
  claude.enable = true;
  kiro-cli.enable = true;
  yazi.enable = true;

  # GUI
  slack.enable = true;
  alacritty.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  firefox.enable = true;
  programs.firefox.package = config.lib.nixGL.wrap pkgs.firefox;
  programs.firefox.languagePacks = [
    "es-AR"
    "en-US"
  ];
  programs.firefox.profiles.gocloud = {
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

  xdg.configFile."mimeapps.list".force = true;
  xdg.dataFile."applications/mimeapps.list".force = true;
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "firefox.desktop";
      "x-scheme-handler/http" = "firefox.desktop";
      "x-scheme-handler/https" = "firefox.desktop";
      "x-scheme-handler/about" = "firefox.desktop";
      "x-scheme-handler/unknown" = "firefox.desktop";
      "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
    };
  };

  # Bluetooth autosuspend fix: add btusb.enable_autosuspend=0 to
  # GRUB_CMDLINE_LINUX_DEFAULT in /etc/default/grub, then run sudo update-grub.
  # GRUB is system-managed so Home Manager can't do this automatically.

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
  xdg.dataFile."wayland-sessions/sway.desktop".text = ''
    [Desktop Entry]
    Name=Sway
    Comment=An i3-compatible Wayland compositor
    Exec=/bin/sh -c '. $HOME/.nix-profile/etc/profile.d/hm-session-vars.sh && exec $HOME/.nix-profile/bin/sway'
    Type=Application
    DesktopNames=sway;wlroots
  '';

  # The soundcore Q30 ignores hardware volume (AT+VGS) in the HFP/HSP
  # headset profile, which Meet switches to when it opens the mic: the sink
  # sits at 0 and every change snaps back to 0. Leaving hfp_ag and hsp_ag
  # out of the list makes PipeWire scale the volume in software for those
  # profiles. A2DP keeps hardware volume. Read by Ubuntu's WirePlumber 0.5;
  # takes effect after `systemctl --user restart wireplumber`.
  xdg.configFile."wireplumber/wireplumber.conf.d/51-bluez-hfp-software-volume.conf".text = ''
    monitor.bluez.properties = {
      bluez5.hw-volume = [ hfp_hf hsp_hs a2dp_sink a2dp_source ]
    }
  '';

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

  # Kiro IDE. The Electron build needs nixGL for GL on non-NixOS.
  # Chromium flags go on the command line: argv.json's "no-sandbox" is not
  # read by Chromium, so the wrapper adds --no-sandbox (the SUID sandbox can't
  # be set up on the read-only Nix store). --password-store stops Electron
  # from asking for an encryption choice, since sway isn't a desktop it knows.
  kiro.enable = true;
  programs.kiro.package = config.lib.nixGL.wrap (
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

  fonts.enable = true;
  sway.enable = true;
  voiceFilter.enable = true;
  # swayidle and swaylock disabled on ubuntu-gocloud (no battery/lid concerns)
  sway.swayidle.enable = false;
  sway.swaylock.enable = false;
  sway.wallpapers = ../../assets/wallpapers;
  veila.enable = true;
  veila.wallpaper = ../../assets/veila-lock.jpg;
  veila.avatar = ../../assets/avatar.png;
  veila.weather.enable = true;
  veila.weather.location = "Buenos Aires";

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

    exec discord
  '';
  waybar.enable = true;
  waybar.battery.enable = true;
  rofi.enable = true;
  swaync.enable = true; # notification center (replaces mako)
  osd.enable = true;
  screenshotin.enable = true;
}
