{
  pkgs,
  lib,
  config,
  ...
}:
{
  options = {
    pgadmin.enable = lib.mkEnableOption "Enables pgadmin";
  };

  config = lib.mkIf config.pgadmin.enable {
    environment.systemPackages = [
      pkgs.pgadmin4-desktopmode
      (pkgs.makeDesktopItem {
        name = "pgadmin4";
        desktopName = "pgAdmin 4";
        exec = "pgadmin4";
        icon = "pgadmin4";
        categories = [
          "Development"
          "Database"
        ];
      })
    ];
  };
}
