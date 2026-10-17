{
  pkgs,
  lib,
  config,
  ...
}:
{
  options.slack.enable = lib.mkEnableOption "Slack desktop client";
  config = lib.mkIf config.slack.enable {
    home.packages = [
      # On non-NixOS, Slack's bundled Chrome sandbox binary can't be given the
      # SUID root ownership it requires (the Nix store is read-only). This causes:
      #   FATAL: The SUID sandbox helper binary was found, but is not configured
      #   correctly ... chrome-sandbox is owned by root and has mode 4755.
      # symlinkJoin + wrapProgram rewrites the slack launcher to pass --no-sandbox,
      # bypassing the SUID check entirely.
      (pkgs.symlinkJoin {
        name = "slack";
        paths = [ pkgs.slack ];
        buildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/slack --add-flags "--no-sandbox"
        '';
      })
    ];
  };
}
