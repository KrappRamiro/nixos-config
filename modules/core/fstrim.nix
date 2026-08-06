{
  lib,
  config,
  ...
}: {
  options = {
    fstrim.enable =
      lib.mkEnableOption "Enables fstrim for SSDs. Please read https://wiki.archlinux.org/title/Solid_state_drive before enabling";
  };

  config = lib.mkIf config.fstrim.enable {
    services.fstrim.enable = true;
  };
}
