{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.npm.enable = lib.mkEnableOption "npm";

  config = lib.mkIf config.npm.enable {
    home = {
      packages = [ pkgs.nodejs ];

      file.".npmrc".text = ''
        prefix=''${HOME}/mutable_node_modules
      '';

      sessionPath = [ "$HOME/mutable_node_modules/bin" ];

      activation.createMutableNodeModules = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        mkdir -p "$HOME/mutable_node_modules"
      '';
    };

  };
}
