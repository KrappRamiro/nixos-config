{
  pkgs,
  lib,
  config,
  ...
}: {
  options = {
    nix-du.enable =
      lib.mkEnableOption
      "Enables nix-du, a tool to visualize nix store space usage as a graph";
  };

  config = lib.mkIf config.nix-du.enable {
    environment.systemPackages = [
      pkgs.nix-du
      pkgs.graphviz
    ];
  };
}
