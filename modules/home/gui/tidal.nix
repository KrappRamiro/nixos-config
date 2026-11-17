{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.tidal;
in
{
  options.tidal = {
    # tidal-hifi wraps Tidal web in Electron and exposes its own MPRIS player.
    # Its next/previous click the UI buttons, so the media keys react at once;
    # Tidal web in Firefox takes about 2 s per key press through Media Session.
    enable = lib.mkEnableOption "tidal-hifi, a Tidal desktop client";
    package = lib.mkPackageOption pkgs "tidal-hifi" { };
    noSandbox = lib.mkEnableOption ''
      --no-sandbox on the launcher. On non-NixOS, Electron's chrome-sandbox
      can't get the SUID root ownership it needs from the read-only Nix store'';
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      (
        if cfg.noSandbox then
          # The desktop entry runs plain `tidal-hifi` from PATH, so replacing
          # the binary is enough; no desktop file rewrite needed.
          pkgs.symlinkJoin {
            name = "tidal-hifi";
            paths = [ cfg.package ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              rm $out/bin/tidal-hifi
              makeWrapper ${lib.getExe cfg.package} $out/bin/tidal-hifi \
                --add-flags "--no-sandbox"
            '';
          }
        else
          cfg.package
      )
    ];
  };
}
