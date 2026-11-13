{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.voiceFilter;

  # A standalone PipeWire client (same base as share/pipewire/filter-chain.conf)
  # that loads only our filter. Its own file instead of a fragment in
  # ~/.config/pipewire/filter-chain.conf.d/, so a distro filter-chain.service
  # (Ubuntu ships one) never tries to load the Nix-built plugin with the
  # distro's libraries.
  config' = pkgs.writeText "voice-filter.conf" ''
    context.properties = {
      log.level = 0
    }
    context.spa-libs = {
      audio.convert.* = audioconvert/libspa-audioconvert
      support.*       = support/libspa-support
    }
    context.modules = [
      { name = libpipewire-module-rt
        args = { }
        flags = [ ifexists nofail ]
      }
      { name = libpipewire-module-protocol-native }
      { name = libpipewire-module-client-node }
      { name = libpipewire-module-adapter }
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "Micrófono con filtro"
          media.name       = "Micrófono con filtro"
          filter.graph = {
            nodes = [
              # Cuts rumble, desk thumps and fan hum below the voice range.
              { type  = builtin
                name  = highpass
                label = bq_highpass
                control = { "Freq" = ${toString cfg.highpassHz} "Q" = 0.707 }
              }
              # RNNoise: neural noise suppression trained on speech.
              { type   = ladspa
                name   = rnnoise
                plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so"
                label  = noise_suppressor_mono
                control = {
                  "VAD Threshold (%)"          = ${toString cfg.vadThreshold}
                  "VAD Grace Period (ms)"      = 200
                  "Retroactive VAD Grace (ms)" = 0
                }
              }
            ]
            links = [
              { output = "highpass:Out" input = "rnnoise:Input" }
            ]
          }
          audio.rate     = 48000
          audio.position = [ MONO ]
          capture.props = {
            node.name    = "voice_filter.capture"
            node.passive = true
          }
          playback.props = {
            node.name   = "voice_filter.source"
            media.class = Audio/Source
          }
        }
      }
    ]
  '';
in
{
  options.voiceFilter = {
    enable = lib.mkEnableOption ''
      a filtered microphone source ("Micrófono con filtro"): high-pass plus
      RNNoise noise suppression on the default mic. Runs as its own PipeWire
      client from nixpkgs, so it works the same on NixOS and on Ubuntu's
      PipeWire'';

    highpassHz = lib.mkOption {
      type = lib.types.float;
      default = 80.0;
      description = "High-pass cutoff in Hz. Voice fundamentals start around 85 Hz.";
    };

    vadThreshold = lib.mkOption {
      type = lib.types.float;
      default = 50.0;
      description = ''
        RNNoise voice activity threshold in percent. Below it the output is
        muted. Raise it if background noise leaks through between words,
        lower it if the start of words gets cut.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.voice-filter = {
      Unit = {
        Description = "PipeWire filter-chain: filtered microphone (high-pass + RNNoise)";
        After = [ "pipewire.service" ];
        BindsTo = [ "pipewire.service" ];
      };
      Service = {
        ExecStart = "${pkgs.pipewire}/bin/pipewire -c ${config'}";
        # NixOS's pipewire jack.enable exports LD_LIBRARY_PATH, which can
        # make this Nix binary load mismatched libraries.
        UnsetEnvironment = [ "LD_LIBRARY_PATH" ];
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "pipewire.service" ];
    };
  };
}
