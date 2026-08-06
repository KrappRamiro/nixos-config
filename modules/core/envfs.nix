{ lib, config, ... }: {
  options.core.envfs.enable = lib.mkEnableOption "envfs, so scripts with hardcoded shebangs like #!/bin/bash resolve on NixOS";

  config = lib.mkIf config.core.envfs.enable {
    services.envfs.enable = true;
  };
}
