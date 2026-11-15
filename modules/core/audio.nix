{ pkgs, ... }: {
  services.pulseaudio.enable = false; # Use pipewire, the modern sound subsystem
  security.rtkit.enable = true; # Enable RealtimeKit for audio purposes

  # audio
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # No jack.enable: nixpkgs deprecated it because it puts PipeWire's JACK
    # libraries on a global LD_LIBRARY_PATH. Run JACK programs through
    # `pw-jack <program>` instead.
    # Copypasted from ZaneyOS
    extraConfig.pipewire."92-low-latency" = {
      "context.properties" = {
        "default.clock.rate" = 48000;
        "default.clock.quantum" = 256;
        "default.clock.min-quantum" = 256;
        "default.clock.max-quantum" = 256;
      };
    };

    # Bluetooth codecs and volume, in WirePlumber 0.5 syntax (the old
    # "bluez-monitor.conf" = { properties = ...; } form was 0.4 and is
    # ignored). Hardware volume stays on for A2DP but not for the HFP/HSP
    # headset profile: the soundcore Q30 ignores AT+VGS there, so the sink
    # sits at 0 in calls and every change snaps back. Leaving hfp_ag and
    # hsp_ag out makes PipeWire scale those in software. Same fix as the
    # wireplumber.conf.d file in hosts/ubuntu-gocloud/home.nix.
    wireplumber.extraConfig."51-bluez" = {
      "monitor.bluez.properties" = {
        "bluez5.enable-sbc-xq" = true;
        "bluez5.enable-msbc" = true;
        "bluez5.enable-hw-volume" = true;
        "bluez5.hw-volume" = [
          "hfp_hf"
          "hsp_hs"
          "a2dp_sink"
          "a2dp_source"
        ];
      };
    };

    # Copypasted from ZaneyOS
    extraConfig.pipewire-pulse."92-low-latency" = {
      context.modules = [
        {
          name = "libpipewire-module-protocol-pulse";
          args = {
            pulse = {
              min.req = "256/48000";

              default.req = "256/48000";

              max.req = "256/48000";

              min.quantum = "256/48000";

              max.quantum = "256/48000";
            };
          };
        }
      ];
    };
  };

  environment.systemPackages = with pkgs; [
    pavucontrol # PulseAudio Volume Control
    pamixer # Command-line mixer for PulseAudio
    bluez # Bluetooth support
    bluez-tools # Bluetooth tools
  ];
}
