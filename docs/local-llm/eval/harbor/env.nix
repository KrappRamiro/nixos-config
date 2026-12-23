# Tools on PATH inside the Harbor task containers. The containers mount the
# host's /nix and talk to the host's nix daemon, so this closure is not
# copied anywhere: build it on the host and point the image's PATH at it.
#   nix build --impure -f docs/local-llm/eval/harbor/env.nix -o <gcroot>
let
  flake = builtins.getFlake "git+file://${toString ../../../..}";
  sys = "x86_64-linux";
  open =
    input:
    import input {
      system = sys;
      config.allowUnfree = true;
    };
  pkgs = open flake.inputs.nixpkgs;
  # Same Claude Code as claude-local on the host (the claude-code-nix input).
  claude = flake.inputs.claude-code-nix.packages.${sys}.claude-code;
in
pkgs.buildEnv {
  name = "harbor-eval-env";
  paths = with pkgs; [
    bashInteractive
    coreutils
    findutils
    gnugrep
    gnused
    gawk
    diffutils
    gnutar
    gzip
    which
    procps
    curl
    cacert
    git
    jq
    just
    nix
    python3
    socat
    deadnix
    statix
    nixfmt
    ripgrep
    claude
  ];
}
