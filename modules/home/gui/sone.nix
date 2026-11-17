{
  pkgs,
  lib,
  config,
  ...
}:
{
  # SONE, a native Linux TIDAL client (https://github.com/lullabyX/sone).
  options.sone = {
    enable = lib.mkEnableOption "SONE, a native TIDAL client";
    package = lib.mkPackageOption pkgs "sone" { };
  };

  config = lib.mkIf config.sone.enable {
    home.packages = [ config.sone.package ];
  };
}
