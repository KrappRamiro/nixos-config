{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.bluetoothFiles = {
    enable = lib.mkEnableOption "Manage the directory where Bluetooth-received files are stored (via Overskride).";
    directory = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/bluetooth-received-files";
      description = "Path where Overskride saves files received over Bluetooth OBEX.";
    };
  };

  config = lib.mkIf config.bluetoothFiles.enable {
    # Override Overskride's store-folder via dconf — gets read on next launch.
    dconf.settings."io/github/kaii_lb/Overskride".store-folder = config.bluetoothFiles.directory;

    # Create the directory if it doesn't exist (idempotent).
    home.activation.bluetoothFilesDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      $DRY_RUN_CMD mkdir -p $VERBOSE_ARG "${config.bluetoothFiles.directory}"
    '';
  };
}
