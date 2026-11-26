# DDC/CI: control external monitors (brightness, input) over I2C with
# ddcutil, used by the monitor-brightness keys in sway.nix.
# Permissions: https://www.ddcutil.com/i2c_permissions/
{ pkgs, ... }:
{
  # Loads i2c-dev, so /dev/i2c-* exist
  hardware.i2c.enable = true;
  # ddcutil's rule gives the logged-in user (uaccess) the video card's I2C buses
  services.udev.packages = [ pkgs.ddcutil ];
}
