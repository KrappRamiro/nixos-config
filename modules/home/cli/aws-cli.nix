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

    home.packages = [
      pkgs.ssm-session-manager-plugin
      pkgs.granted
    ];

    # alias requerido por granted: sin source, las variables de entorno no llegan al shell actual
    programs.zsh.shellAliases.assume = "source assume";

    # wrapper de AWS CLI para recordarme que tengo que correr assume para seleccionar un profile
    programs.zsh.initContent = ''
      aws() {
        if [[ -z "$AWS_PROFILE" && -z "$AWS_ACCESS_KEY_ID" ]]; then
          echo "[!] No hay profile activo. Corré 'assume' para seleccionar uno."
        fi
        command aws "$@"
      }
    '';
  };
}
