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

  # llama.cpp moves faster than nixpkgs: v1.1.1 is the first release that
  # loads Qwen4 (ggml-org/llama.cpp#33626). Drop this override once nixpkgs
  # ships v1.1.1 or later.
  llama-cpp-src = pkgs.llama-cpp.overrideAttrs (old: rec {
    version = "1.1.1";
    src = pkgs.fetchFromGitHub {
      owner = "ggml-org";
      repo = "llama.cpp";
      tag = "v${version}";
      hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
    };
    # The web UI moved from tools/ui in 1.0.
    npmRoot = "ui/apps/chat";
    npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
    preConfigure = ''
      pushd ui/apps/chat
      LLAMA_BUILD_NUMBER=12977 npm run build
      popd
    '';
    # Later -D values win in CMake: report the right build in --version.
    cmakeFlags = old.cmakeFlags ++ [
      (lib.cmakeFeature "LLAMA_BUILD_NUMBER" "12977")
      (lib.cmakeFeature "LLAMA_BUILD_COMMIT" "731c011")
    ];
    # Upstream tests that need hardware or network; nixpkgs skips them from 1.1.
    disabledTests = old.disabledTests ++ [
      "test-kv-cache-scales"
      "test-mtmd-impl"
    ];
  });
  llama-cpp =
    if cfg.backend == "rocm" then
      llama-cpp-src.override {
        rocmSupport = true;
        # Only this GPU's kernels: building for every target takes hours.
        rocmGpuTargets = [ "gfx1201" ];
      }
    else
      llama-cpp-src.override { vulkanSupport = true; };
  llama-server = lib.getExe' llama-cpp "llama-server";

  # Both backends also see the Radeon 610M iGPU as a second device. Pinning
  # the device keeps all GPU work on the RX 9070 (MoE experts that do not
  # fit go to the CPU, never to the iGPU).
  device = if cfg.backend == "rocm" then "ROCm0" else "Vulkan0";

  # Read-only diagnostics for memory and I/O problems of llama-server, run
  # with sudo (see security.sudo.extraRules below).
  llmDiag = pkgs.writeShellApplication {
    name = "llm-diag";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      pkgs.gnugrep
      pkgs.gawk
      pkgs.procps
      pkgs.perf
      pkgs.systemd
    ];
    text = ''
      usage() {
        echo "usage: llm-diag proc PID | fincore | perf PID SECONDS | amdgpu | vram | dropcaches | rm-model FILE | optimise-timer stop|start" >&2
        exit 2
      }
      num() { [[ "''${1:-}" =~ ^[0-9]+$ ]] || usage; }
      case "''${1:-}" in
        proc)
          # I/O counters, memory, kernel stack of a process and its threads.
          num "''${2:-}"; p=/proc/$2
          cat "$p/comm" "$p/io"
          grep -E 'Rss|Pss|Swap|Locked|Anon|File' "$p/smaps_rollup" || true
          grep -E 'State|VmLck|VmPin|Threads' "$p/status"
          for t in "$p"/task/*; do
            echo "== thread $(basename "$t") $(cat "$t/comm") $(cut -d' ' -f10,12,14,15 "$t/stat")"
            cat "$t/stack" 2> /dev/null | head -12
          done
          ;;
        fincore)
          # How much of each model file is in the page cache.
          fincore ${cfg.modelDir}/*.gguf
          ;;
        perf)
          # Where a process spends CPU time, with call graphs.
          num "''${2:-}"; num "''${3:-}"
          out=$(mktemp -d)
          perf record -q -g -o "$out/perf.data" -p "$2" -- sleep "$3" > /dev/null 2>&1
          perf report -q --stdio --no-children -i "$out/perf.data" 2> /dev/null | head -120
          rm -rf "$out"
          ;;
        dropcaches)
          # Empty the page cache, so every benchmark run starts cold.
          sync
          echo 3 > /proc/sys/vm/drop_caches
          ;;
        amdgpu)
          # GPU memory allocations of each process (GEM objects).
          for d in /sys/kernel/debug/dri/*/; do
            [ -f "$d/amdgpu_gem_info" ] || continue
            echo "== $d"
            head -c 20000 "$d/amdgpu_gem_info"
          done
          ;;
        vram)
          # VRAM per process and GPU, summed over its GEM objects, and
          # what the driver reports for each llama-server (fdinfo). An
          # independent check of mem_info_vram_used, which the monitor reads.
          for d in /sys/kernel/debug/dri/0000:*/; do
            [ -f "$d/amdgpu_gem_info" ] || continue
            echo "== $(basename "$d")"
            awk '/^pid/ { p = $2 " " $4 } / byte VRAM/ { s[p] += $2 }
              END { for (k in s) printf "%8d MiB  pid %s\n", s[k] / 1048576, k }' "$d/amdgpu_gem_info" | sort -rn
          done
          # ROCm allocations (KFD) are not GEM objects of a DRM file, so
          # they are missing above; fdinfo counts them.
          for p in $(pgrep -x llama-server); do
            echo "== llama-server $p (fdinfo drm-total-vram)"
            awk '/^drm-pdev/ { d = $2 } /^drm-total-vram/ { s[d] += $2 }
              END { for (k in s) printf "%8d MiB  %s\n", s[k] / 1024, k }' /proc/"$p"/fdinfo/* 2> /dev/null || true
          done
          ;;
        rm-model)
          # Delete a model file that no model in the config uses any more.
          # Only a plain file name ending in .gguf (or .gguf.part) inside the
          # model directory; never a file the current config downloads.
          f="''${2:-}"
          [[ "$f" =~ ^[A-Za-z0-9._-]+\.gguf(\.part)?$ ]] || usage
          for used in ${lib.escapeShellArgs (map baseNameOf configuredFiles)}; do
            if [ "''${f%.part}" = "$used" ]; then
              echo "llm-diag: $f is in use by the config" >&2
              exit 1
            fi
          done
          p=${cfg.modelDir}/$f
          [ -f "$p" ] && [ ! -L "$p" ] || { echo "llm-diag: no such model file: $f" >&2; exit 1; }
          rm -f -- "$p"
          echo "deleted $p"
          ;;
        optimise-timer)
          # Pause nix-optimise.timer during a long benchmark (heavy I/O at
          # 04:04 skews the measurements) and turn it back on afterwards.
          case "''${2:-}" in
            stop | start) systemctl "$2" nix-optimise.timer ;;
            *) usage ;;
          esac
          ;;
        *) usage ;;
      esac
    '';
  };

  # Files are stored flat in modelDir, even when the repository keeps them
  # in a folder (unsloth puts each quant of a split model in its own folder).
  configuredFiles = lib.concatMap (m: [ m.file ] ++ m.extraFiles) (lib.attrValues cfg.models);

  localPath = file: "${cfg.modelDir}/${baseNameOf file}";
  modelPath = m: localPath m.file;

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
        "--cache-type-k ${m.cacheTypeK}"
        "--cache-type-v ${m.cacheTypeV}"
        # One slot gets the whole context window instead of a share of it.
        "--parallel 1"
        "--jinja"
        "--no-webui"
      ]
      # ROCm: read the weights into RAM instead of mapping the file. With
      # mmap, weights kept on the CPU stay file-backed pages that the
      # amdgpu driver maps for the GPU (KFD SVM). When the kernel evicts any
      # of them, the driver reads the whole range back from disk before the
      # GPU can go on (svm_range_restore_work), and in long agent runs that
      # never finished: llama-server waited on the GPU forever while the
      # disk read 120 MB/s. Tensors read lazily (Qwen4's n-gram table) are
      # still mapped, but only the CPU reads them. The prompt cache is
      # capped at 4 GiB (default 8) because without mmap the weights already
      # take about 15 GB of RAM. See docs/local-llm/README.md.
      ++ lib.optionals (cfg.backend == "rocm") [
        "--load-mode none"
        "--cache-ram 4096"
      ]
      ++ m.extraArgs
    );
    inherit (m) aliases;
  };

  fetchScript = pkgs.writeShellApplication {
    name = "llama-models-fetch";
    runtimeInputs = [ pkgs.curl ];
    text = lib.concatMapStrings (
      m:
      lib.concatMapStrings (file: ''
        if [ ! -s ${lib.escapeShellArg (localPath file)} ]; then
          echo "Downloading ${m.repo}/${file}"
          curl --fail --location --retry 5 --continue-at - \
            --output ${lib.escapeShellArg "${localPath file}.part"} \
            ${lib.escapeShellArg "https://huggingface.co/${m.repo}/resolve/${m.rev}/${file}"}
          mv ${lib.escapeShellArg "${localPath file}.part"} ${lib.escapeShellArg (localPath file)}
        fi
      '') ([ m.file ] ++ m.extraFiles)
    ) (lib.attrValues cfg.models);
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
      extraFiles = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" ];
        description = ''
          Other files of the model in the same repository, downloaded next to
          `file`: the later parts of a split GGUF, which llama.cpp finds on
          its own when given the first part.
        '';
      };
      cacheTypeK = lib.mkOption {
        type = lib.types.str;
        # 8-bit KV cache: half the memory of f16 for a long agent context.
        default = "q8_0";
        description = "KV cache type for keys (f16, q8_0, q4_0).";
      };
      cacheTypeV = lib.mkOption {
        type = lib.types.str;
        default = "q8_0";
        description = "KV cache type for values (f16, q8_0, q4_0).";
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

    environment.systemPackages = [
      llama-cpp
      llmDiag
    ];

    # llm-diag reads what llama-server (user llama) and the kernel do with
    # memory, which a normal user cannot see. It runs without a password
    # because every action is fixed and narrow: reads, `dropcaches` (empties
    # the page cache, no data is lost), `rm-model` (only an unused .gguf in
    # the model directory) and `optimise-timer stop|start`. It takes no paths
    # or commands, only those actions, a numeric PID or a plain file name.
    security.sudo.extraRules = [
      {
        users = [ "krapp" ];
        commands = [
          {
            command = "/run/current-system/sw/bin/llm-diag";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];
  };
}
