{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    awscli.enable = lib.mkEnableOption "Enables the AWS CLI";
  };

  config = lib.mkIf config.awscli.enable {
    programs = {
      awscli = {
        enable = true;
        package = pkgs.awscli2;
      };

      # alias requerido por granted: sin source, las variables de entorno no llegan al shell actual
      zsh.shellAliases.assume = "source assume";

      # wrapper de AWS CLI para recordarme que tengo que correr assume para seleccionar un profile
      zsh.initContent = ''
        aws() {
          if [[ -z "$AWS_PROFILE" && -z "$AWS_ACCESS_KEY_ID" ]]; then
            # si ~/.aws/credentials ya tiene un access key y secret key cargados
            # (ej. perfil "default"), no hace falta assume para tener credenciales
            local creds_file="$HOME/.aws/credentials"
            if [[ ! -f "$creds_file" ]] || ! grep -Eq '^aws_access_key_id[[:space:]]*=[[:space:]]*\S+' "$creds_file" || ! grep -Eq '^aws_secret_access_key[[:space:]]*=[[:space:]]*\S+' "$creds_file"; then
              echo "[!] No hay profile activo. Corré 'assume' para seleccionar uno."
            fi
          fi
          command aws "$@"
        }
      '';
    };

    home.packages = [
      pkgs.ssm-session-manager-plugin
      pkgs.granted
    ];

  };
}
