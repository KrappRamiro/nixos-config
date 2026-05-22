{ lib, config, pkgs, ... }: {
  options.kiro-cli.enable = lib.mkEnableOption "Kiro CLI";

  config = lib.mkIf config.kiro-cli.enable {
    home.packages = [ pkgs.kiro-cli ];
  };
}
