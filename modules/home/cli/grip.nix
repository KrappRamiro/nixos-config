{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    grip.enable = lib.mkEnableOption "grip — preview Markdown files like GitHub locally";
  };

  config = lib.mkIf config.grip.enable {
    home.packages = [ pkgs.python3Packages.grip ];
  };
}
