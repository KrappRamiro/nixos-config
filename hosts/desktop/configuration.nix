# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
# Nix will match by name and automatically inject the inputs
# from specialArgs into the third parameter of this function
{
  ...
}:
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./fans.nix
    ../../modules/core
    ../../modules/drivers
    ../../modules/nix
  ];

  networking.hostName = "desktop";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.05"; # Did you read the comment?

  home-manager.users.krapp = import ./home.nix;

  core = {
    # Drivers settings
    nix-ld.enable = true;

    envfs.enable = true;

    coolercontrol.enable = true;
  };
  drivers.amdgpu = {
    enable = true;
    lact.enable = true;
    overdrive.enable = true; # RX 9070: lets LACT change clocks and power limit
  };
  fonts.dpi = 109; # Samsung Odyssey CRG9

  # Motherboard: Gigabyte B650 AORUS ELITE AX. Its CPU/chassis fans are
  # exposed through an ITE IT8689E Super-I/O chip that the kernel's it87
  # driver won't claim by default: ACPI reserves its I/O port range, and
  # the chip ID needs to be forced explicitly. Without both options, fans
  # show up as read-only or don't show up at all in CoolerControl.
  boot.kernelModules = [ "it87" ];
  boot.extraModprobeConfig = ''
    options it87 ignore_resource_conflict=1 force_id=0x8689
  '';

  pgadmin.enable = true;
  typst.enable = true;
  doctl.enable = true;
  vlc.enable = true;
  calibre-kindle.enable = true;
  nix-du.enable = true;

  # Compressed swap in RAM. The local model reads its weights into RAM (20 to
  # 24 GB of the 31 GB, see `--load-mode none` in modules/nix/local-llm.nix),
  # and without any swap a browser or a build on top of it gets processes
  # killed. zstd packs idle pages about 3 to 1; it never touches the disk.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 25;
  };

  # Self-hosted LLMs for coding agents (llama-swap + llama.cpp on the RX 9070).
  # API on port 8091, reachable from the home LAN only. Weights (about 36 GB)
  # are downloaded to /var/lib/llama-models by the llama-models service.
  # The user's services run without a login, so the overnight test queue
  # (llm-overnight) starts again by itself after a power cut.
  users.users.krapp.linger = true;

  local-llm = {
    enable = true;
    # ROCm: about twice Vulkan's prompt speed on real agent runs (median
    # 720 to 880 against 364 tokens/s), same generation speed. It needs the
    # weights read into RAM instead of mmap (set by the module), or long
    # runs stall. Unlike Vulkan it cannot spill to system RAM when VRAM runs
    # out, so every model keeps a VRAM margin. See docs/local-llm/README.md.
    backend = "rocm";
    lanSubnet = "192.168.1.0/24";
    models = {
      # Qwen4 MoE: 35B parameters, 3B active per token, plus a 20B n-gram
      # table (the second GGUF part) read from RAM a few rows per token.
      # Default: passed 26 of 28 eval runs (the dense Qwen3.8-27B it
      # replaced: 8 of 15) and generates about 5 times faster. Older models
      # (Qwen3.6-35B-A3B, Qwen3.8-27B, Gemma 4, DeepSeek-R1 8B) were removed
      # on 2026-12-12 to free disk. See docs/local-llm/README.md.
      "qwen4-35b-a3b" = {
        repo = "unsloth/Qwen4-35B-A3B-GGUF";
        file = "UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
        extraFiles = [ "UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" ];
        # 128k: same speed as 96k on 22k-token prompts (1771 against 1795
        # tokens/s prompt, 57 against 54 generation). 200k would need 35
        # expert layers in RAM: 14% slower prompts, 31 tokens/s at 177k,
        # and only 6.7 GB of RAM left.
        contextSize = 131072;
        aliases = [
          "qwen"
          "qwen4"
        ];
        extraArgs = [
          # Thinking-mode sampling from the model card.
          "--temp 1.0"
          "--top-p 0.95"
          "--top-k 20"
          "--min-p 0"
          # Read the n-gram table from the file on demand, a few rows per
          # token, instead of loading its 11 GB into RAM.
          "--lazy-mode on"
          "-ot per_layer_token_embd=CPU"
          # -ot turns --fit off, so the placement is explicit: the experts of
          # the first 31 of 41 layers stay in RAM. Peak VRAM 14.3 GB with a
          # 108k-token prompt, leaving room for the desktop: on ROCm with all
          # of it in use, sway hit a GPU reset (black screen). With 29, the
          # 128k context peaked at 15.4 GB.
          "--fit off"
          "-ngl 99"
          "--n-cpu-moe 31"
          "--batch-size 2048"
          "--ubatch-size 2048"
          # The model's own multi-token prediction layer drafts 2 tokens:
          # about 1.5x faster generation in our benchmark.
          "--spec-type draft-mtp"
          "--spec-draft-n-max 2"
        ];
      };
      # Candidates for a fast model that fits in VRAM, under test since
      # 2026-12-12 (docs/local-llm/README.md, Overnight runs). Not used by
      # default. --fit stays on: it moves experts to RAM only if the 128k
      # context does not fit, keeping 2 GiB free for the ROCm margin.
      #
      # OpenAI gpt-oss 20B: MoE, 3.6B active, MXFP4 as released. Sampling
      # (temperature 1, top-p 1) from openai/gpt-oss-20b generation_config.
      # Reasoning effort is low/medium/high through the harmony template;
      # high is the level OpenAI reports SWE-bench at. Native 128k context.
      gpt-oss-20b = {
        repo = "ggml-org/gpt-oss-20b-GGUF";
        rev = "41e8a94d15d62070b36cf4553a0250717ecf46b8";
        file = "gpt-oss-20b-MXFP4.gguf";
        contextSize = 131072;
        aliases = [ "gpt-oss" ];
        extraArgs = [
          "--temp 1.0"
          "--top-p 1.0"
          "--top-k 0"
          "--min-p 0"
          "--reasoning-effort high"
          "--fit-target 2048"
        ];
      };
      # OpenBMB MiniCPM5 15B-A2.5B: MoE, Q4_K_M (Q8_0 is 16 GB, no room for
      # the KV cache). Needs llama.cpp b12847 or later. Thinking-mode
      # sampling and --min-p 0 (llama.cpp's 0.05 default causes repetition)
      # from the model card openbmb/MiniCPM5-15B-A2.5B-GGUF.
      minicpm5-15b-a2_5b = {
        repo = "openbmb/MiniCPM5-15B-A2.5B-GGUF";
        rev = "9f0e57b2c67d789c4d746ea10090653fa37886c9";
        file = "MiniCPM5-15B-A2.5B-Q4_K_M.gguf";
        contextSize = 131072;
        aliases = [ "minicpm5" ];
        extraArgs = [
          "--temp 1.0"
          "--top-p 0.95"
          "--min-p 0"
          # The card's setting for repetitive output: without it the smoke
          # test looped on the same tool call (ls of a misspelled folder)
          # for 9 minutes.
          "--repeat-penalty 1.05"
          "--fit-target 2048"
        ];
      };
    };
  };
}
