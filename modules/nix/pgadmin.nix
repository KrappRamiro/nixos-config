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
      # pgadmin 9.18 regression tests fail against the newer PostgreSQL in nixpkgs
      # (expected SQL lacks pg_attver). Drop once nixpkgs fixes it.
      (pkgs.pgadmin4-desktopmode.overridePythonAttrs { doCheck = false; })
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
