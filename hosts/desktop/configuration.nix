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
  # API on port 8091, reachable from the home LAN only. Weights (about 41 GB)
  # are downloaded to /var/lib/llama-models by the llama-models service.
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
      # Fast coding model. MoE with 3B active parameters: llama.cpp keeps the
      # attention layers on the GPU and moves the experts that do not fit
      # into RAM (--fit, on by default). About 47 tokens/s with the 200k
      # context (60 with 128k). Got one of three
      # test questions wrong where the 27B was right.
      "qwen3.6-35b-a3b" = {
        repo = "unsloth/Qwen3.6-35B-A3B-GGUF";
        file = "Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf";
        contextSize = 204800;
        aliases = [ "qwen-fast" ];
        extraArgs = [
          "--temp 0.6"
          "--top-p 0.95"
          "--top-k 20"
          "--min-p 0"
          # Bigger batches: the experts kept in RAM are copied to the GPU
          # once per batch, so prompt processing is about twice as fast.
          "--batch-size 2048"
          "--ubatch-size 2048"
          # Results of parallel tool calls in call order (see the comment at
          # the end of the file).
          "--chat-template-file ${./qwen3.6-chat-template.jinja}"
        ];
      };
      # Previous default. Dense: all 27B parameters work on every token. On
      # the eval suite it passed 8 of 15 runs where Qwen4 passed 26 of 28. Slow because the weights do not fit in VRAM:
      # 48 of 65 layers are on the GPU and the rest read from RAM, which is
      # the limit (DDR5-6000 is already at full speed). Generation is about
      # 9 tokens/s with this 96k context, 7 with 200k; no agent request has
      # gone over 63k. Thinking-mode sampling from the model card.
      "qwen3.8-27b" = {
        repo = "unsloth/Qwen3.8-27B-GGUF";
        file = "Qwen3.8-27B-UD-Q4_K_XL.gguf";
        contextSize = 98304;
        aliases = [ "qwen-27b" ];
        extraArgs = [
          "--temp 1.0"
          "--top-p 0.95"
          "--top-k 20"
          "--min-p 0"
          # The template defaults to xhigh, which thought 2 to 4 times longer
          # on our tasks than medium did, for the same answers.
          "--reasoning-effort medium"
          # Fixed copy of the upstream template, see the comments at the end
          # of the file: a system message after the first turn no longer
          # throws (every claude-local request failed with HTTP 500), and
          # results of parallel tool calls are given in the order of the
          # calls (the model mixed them up when they came back reordered).
          "--chat-template-file ${./qwen3.8-chat-template.jinja}"
          # Speculative decoding from n-grams already in the context: when
          # the output repeats it (edits, rewritten files) generation is
          # about 5x faster, and prompt processing does not slow down. MTP
          # (--spec-type draft-mtp) added little on top and halved prompt
          # speed in our benchmark.
          "--spec-type ngram-mod"
          # --fit leaves 2 GiB free instead of 1: with 1 the peak reached
          # 15.7 GB on a 25k prompt, too close to full on ROCm.
          "--fit-target 2048"
        ];
      };
      # Qwen4 MoE: 35B parameters, 3B active per token, plus a 20B n-gram
      # table (the second GGUF part) read from RAM a few rows per token.
      # Default: passed 26 of 28 eval runs (qwen3.8-27b: 8 of 15) and
      # generates about 5 times faster. See docs/local-llm/README.md.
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
      # MoE with 4B active parameters. This quant fits in VRAM.
      "gemma-4-26b-a4b" = {
        repo = "unsloth/gemma-4-26B-A4B-it-GGUF";
        file = "gemma-4-26B-A4B-it-UD-IQ4_XS.gguf";
        contextSize = 65536;
        aliases = [ "gemma" ];
        extraArgs = [
          "--temp 1.0"
          "--top-p 0.95"
          "--top-k 64"
        ];
      };
      # The only current DeepSeek model that fits this machine: every
      # DeepSeek V4 build is over 200 GB. Reasoning model, weak at tools.
      "deepseek-r1-0528-qwen3-8b" = {
        repo = "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF";
        file = "DeepSeek-R1-0528-Qwen3-8B-UD-Q4_K_XL.gguf";
        contextSize = 32768;
        aliases = [ "deepseek" ];
        extraArgs = [
          "--temp 0.6"
          "--top-p 0.95"
        ];
      };
    };
  };
}
