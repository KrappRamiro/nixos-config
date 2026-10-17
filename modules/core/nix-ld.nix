{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.core.nix-ld.enable = lib.mkEnableOption "nix-ld for running dynamically-linked binaries";

  config = lib.mkIf config.core.nix-ld.enable {
    programs.nix-ld = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc
        zlib
      ];
    };
  };
}
