{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    steam.enable = lib.mkEnableOption "Enables Steam game client";
  };

  config = lib.mkIf config.steam.enable {
    programs.mangohud = {
      enable = true;
      package = pkgs.mangohud;
    };

    # REMINDER, manual steps in Steam (also in README.md, "Gaming"):
    #   1. Restart Steam after a deploy that changes Proton GE.
    #   2. Steam > Settings > Compatibility > Default compatibility tool:
    #      pick "GE-Proton" (proton-ge-bin, no version number in the name).
    #      Per game instead: game Properties > Compatibility.
    #   3. Per game, launch options, for example:
    #        gamescope -f -- gamemoderun %command%
    #
    # Steam, Proton GE, gamemode and gamescope come from `programs.*` in the
    # host's configuration.nix: they need system-level 32-bit graphics, udev
    # rules or capabilities, and a copy here would be a second one on PATH.
    #
    # gamescope: Valve's nested Wayland compositor for games.
    # Useful on Sway (tiling WM) and for FSR upscaling to save battery.
    # Set per-game in Steam launch options, not globally.
    #
    # HOW TO USE:
    #   Basic (fixes fullscreen/tiling issues):
    #     gamescope -f -- %command%
    #
    #   Force resolution + fullscreen:
    #     gamescope -W 1920 -H 1200 -f -- %command%
    #
    #   FSR upscaling (render at lower res, upscale to native, good for battery):
    #     gamescope -W 1920 -H 1200 -w 1280 -h 720 --fsr-upscaling -f -- %command%
    #
    #   Cap frame rate (battery/heat savings):
    #     gamescope -r 30 -f -- %command%
    #
    #   Combined (FSR + frame cap + MangoHud overlay):
    #     gamescope -W 1920 -H 1200 -w 1280 -h 720 --fsr-upscaling -r 30 -f -- mangohud %command%
    #
    #   With gamemode:
    #     gamescope -f -- gamemoderun %command%
    home.packages = [
      # Wine prefix manager for Windows programs that don't come from Steam.
      pkgs.bottles
    ];
  };
}
