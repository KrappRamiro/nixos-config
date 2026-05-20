{ pkgs, lib, config, ... }: {
  options.slack.enable = lib.mkEnableOption "Slack desktop client";
  config = lib.mkIf config.slack.enable {
    home.packages = [ pkgs.slack ];
  };
}
