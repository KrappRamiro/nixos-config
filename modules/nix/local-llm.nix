{
  pkgs,
  lib,
  config,
  ...
}:
# Self-hosted LLMs for coding agents.
#
# llama-swap (one HTTP endpoint, OpenAI and Anthropic compatible) starts one
# llama-server (llama.cpp) per model on demand and stops it when another model
# is requested, so only one model sits in VRAM at a time.
#
# Weights live in `modelDir` (outside the Nix store). The `llama-models`
# service downloads every model listed in `models` that is missing there, and
# `llama-api-key` creates the API key on first boot.
let
  cfg = config.local-llm;

  llama-cpp =
    if cfg.backend == "rocm" then
      pkgs.llama-cpp.override { rocmSupport = true; }
    else
      pkgs.llama-cpp.override { vulkanSupport = true; };
  llama-server = lib.getExe' llama-cpp "llama-server";

  # Both backends also see the Radeon 610M iGPU as a second device. Pinning
  # the device keeps all GPU work on the RX 9070 (MoE experts that do not
  # fit go to the CPU, never to the iGPU).
  device = if cfg.backend == "rocm" then "ROCm0" else "Vulkan0";

  modelPath = m: "${cfg.modelDir}/${m.file}";

  mkSwapModel = _name: m: {
    cmd = lib.concatStringsSep " " (
      [
        llama-server
        "--port \${PORT}"
        "--host 127.0.0.1"
        "--model ${modelPath m}"
        "--device ${device}"
        "--ctx-size ${toString m.contextSize}"
        "--flash-attn on"
        # 8-bit KV cache: half the memory of f16 for a long agent context.
        "--cache-type-k q8_0"
        "--cache-type-v q8_0"
        # One slot gets the whole context window instead of a share of it.
        "--parallel 1"
        "--jinja"
        "--no-webui"
      ]
      ++ m.extraArgs
    );
    inherit (m) aliases;
  };

  fetchScript = pkgs.writeShellApplication {
    name = "llama-models-fetch";
    runtimeInputs = [ pkgs.curl ];
    text = lib.concatMapStrings (m: ''
      if [ ! -s ${lib.escapeShellArg (modelPath m)} ]; then
        echo "Downloading ${m.repo}/${m.file}"
        curl --fail --location --retry 5 --continue-at - \
          --output ${lib.escapeShellArg "${modelPath m}.part"} \
          ${lib.escapeShellArg "https://huggingface.co/${m.repo}/resolve/${m.rev}/${m.file}"}
        mv ${lib.escapeShellArg "${modelPath m}.part"} ${lib.escapeShellArg (modelPath m)}
      fi
    '') (lib.attrValues cfg.models);
  };

  # Runs as root so the key can be group `users`: readable by people on this
  # machine, not by other services.
  keyScript = pkgs.writeShellApplication {
    name = "llama-api-key";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.openssl
    ];
    text = ''
      umask 077
      key=${cfg.modelDir}/api-key
      if [ ! -s "$key" ]; then
        openssl rand -hex 32 > "$key"
      fi
      printf 'LLAMA_SWAP_API_KEY=%s\n' "$(cat "$key")" > ${cfg.modelDir}/api-key.env
      chown root:users "$key"
      chmod 0640 "$key"
      chown root:root ${cfg.modelDir}/api-key.env
      chmod 0600 ${cfg.modelDir}/api-key.env
    '';
  };

  modelType = lib.types.submodule {
    options = {
      repo = lib.mkOption {
        type = lib.types.str;
        example = "unsloth/Qwen3.6-35B-A3B-GGUF";
        description = "Hugging Face repository that holds the GGUF file.";
      };
      file = lib.mkOption {
        type = lib.types.str;
        description = "GGUF file name inside the repository.";
      };
      rev = lib.mkOption {
        type = lib.types.str;
        default = "main";
        description = "Branch or commit to download from.";
      };
      contextSize = lib.mkOption {
        type = lib.types.ints.positive;
        default = 65536;
        description = "Context window in tokens.";
      };
      aliases = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Other model names that route to this model.";
      };
      extraArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra llama-server arguments (sampling, offload).";
      };
    };
  };
in
{
  options.local-llm = {
    enable = lib.mkEnableOption "self-hosted LLMs served by llama-swap and llama.cpp";

    backend = lib.mkOption {
      type = lib.types.enum [
        "vulkan"
        "rocm"
      ];
      default = "vulkan";
      description = "llama.cpp GPU backend.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8091;
      description = "Port of the API (llama-swap).";
    };

    lanSubnet = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "192.168.1.0/24";
      description = ''
        IPv4 subnet allowed to reach the API through the firewall. Null keeps
        the port closed (localhost only).
      '';
    };

    modelDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/llama-models";
      description = "Where model weights and the API key are stored.";
    };

    models = lib.mkOption {
      type = lib.types.attrsOf modelType;
      default = { };
      description = "Models served by llama-swap, keyed by the API model name.";
    };
  };

  config = lib.mkIf cfg.enable {
    users = {
      users.llama = {
        isSystemUser = true;
        group = "llama";
        description = "Local LLM server";
      };
      groups.llama = { };
    };

    systemd = {
      tmpfiles.rules = [ "d ${cfg.modelDir} 0755 llama llama -" ];

      services = {
        # Creates the API key before llama-swap starts.
        llama-api-key = {
          description = "Create the local LLM API key";
          wantedBy = [ "multi-user.target" ];
          before = [ "llama-swap.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = lib.getExe keyScript;
          };
        };

        # Downloads missing weights. Type exec (not oneshot) so neither boot nor
        # nixos-rebuild waits for a 20 GB download.
        llama-models = {
          description = "Download missing local LLM weights";
          wantedBy = [ "multi-user.target" ];
          after = [
            "network-online.target"
            "systemd-tmpfiles-setup.service"
          ];
          wants = [ "network-online.target" ];
          restartTriggers = [ fetchScript ];
          serviceConfig = {
            Type = "exec";
            User = "llama";
            Group = "llama";
            ExecStart = lib.getExe fetchScript;
            Restart = "on-failure";
            RestartSec = 60;
            ProtectSystem = "strict";
            ReadWritePaths = [ cfg.modelDir ];
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        llama-swap = {
          after = [ "llama-api-key.service" ];
          requires = [ "llama-api-key.service" ];
          serviceConfig = {
            # A fixed user instead of the module's DynamicUser, so the weights in
            # modelDir have a stable owner and can be read for benchmarks.
            DynamicUser = lib.mkForce false;
            User = "llama";
            Group = "llama";
            EnvironmentFile = "${cfg.modelDir}/api-key.env";
            # ROCm loads GPU code objects into executable memory.
            MemoryDenyWriteExecute = lib.mkIf (cfg.backend == "rocm") (lib.mkForce false);
          };
        };
      };
    };

    services.llama-swap = {
      enable = true;
      listenAddress = "0.0.0.0";
      inherit (cfg) port;
      # The key comes from an environment variable that only exists at run
      # time, so `llama-swap -validate` cannot run at build time.
      validateConfigFile = false;
      settings = {
        apiKeys = [ "\${env.LLAMA_SWAP_API_KEY}" ];
        # Also send llama-server output (device, offload, speed) to the journal.
        logToStdout = "proxy,upstream";
        # Loading a 20 GB model from disk can take a while.
        healthCheckTimeout = 300;
        # Free the VRAM after 30 idle minutes.
        globalTTL = 1800;
        models = lib.mapAttrs mkSwapModel cfg.models;
      };
    };

    # Accept the API port only from the LAN subnet, on any interface.
    networking.firewall = lib.mkIf (cfg.lanSubnet != null) {
      extraCommands = ''
        iptables -A nixos-fw -p tcp -s ${cfg.lanSubnet} --dport ${toString cfg.port} -j nixos-fw-accept
      '';
      extraStopCommands = ''
        iptables -D nixos-fw -p tcp -s ${cfg.lanSubnet} --dport ${toString cfg.port} -j nixos-fw-accept || true
      '';
    };

    environment.systemPackages = [ llama-cpp ];
  };
}
