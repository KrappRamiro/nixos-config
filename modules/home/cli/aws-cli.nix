{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    awscli.enable = lib.mkEnableOption "Enables the AWS CLI";
  };

  config = lib.mkIf config.awscli.enable {
    programs.awscli = {
      enable = true;
      package = pkgs.awscli2;
      settings = {
        default = {
          region = "us-east-1";
          output = "json";
        };
      };
    };

    home.sessionVariables = {
      AWS_CONFIG_FILE = "${config.home.homeDirectory}/.aws/file-used-to-stop-aws-login-to-complain-about-a-read-only-filesystem";
    };
    home.packages = [
      pkgs.ssm-session-manager-plugin
    ];
  };
}
