{
  lib,
  pkgs,
  config,
  ...
}:
with lib;
let
  cfg = config.drivers.amdgpu;
in
{
  options.drivers.amdgpu = {
    enable = mkEnableOption "Enable AMD Drivers";
    # LACT: GUI and daemon to monitor the GPU and set power profiles, clocks,
    # power limit and fan curves. The closest thing to AMD Adrenalin on Linux.
    lact.enable = mkEnableOption "LACT GPU control panel";
    # Unlocks clock, voltage and power limit changes in LACT through the
    # amdgpu.ppfeaturemask kernel parameter. Only worth it on a dedicated GPU.
    overdrive.enable = mkEnableOption "amdgpu overdrive (overclocking)";
  };

  config = mkIf cfg.enable {
    systemd.tmpfiles.rules = [ "L+    /opt/rocm/hip   -    -    -     -    ${pkgs.rocmPackages.clr}" ];
    services.xserver.videoDrivers = [ "amdgpu" ];
    services.lact.enable = cfg.lact.enable;
    hardware.amdgpu.overdrive.enable = cfg.overdrive.enable;
  };
}
