{
  pkgs,
  lib,
  config,
  ...
}:
{
  options = {
    calibre-kindle.enable = lib.mkEnableOption "Enables Calibre e-book manager with Kindle/USB and CBR/CBZ support";
  };

  config = lib.mkIf config.calibre-kindle.enable {
    # Required for USB device connectivity (e.g. Kindle)
    services.udisks2.enable = true;

    environment.systemPackages = [
      (
        (pkgs.calibre.override {
          unrarSupport = true;
        }).overrideAttrs
          {
            # The override is built locally, and calibre 9.17's own test suite fails in test_clone.
            # The failing test is an index error in its test fixture, unrelated to unrar.
            # Remove this when nixpkgs fixes it.
            doCheck = false;
            doInstallCheck = false;
          }
      )
    ];
  };
}
