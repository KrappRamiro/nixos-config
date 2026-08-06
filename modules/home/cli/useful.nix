{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    useful.enable =
      lib.mkEnableOption
      "Enables useful programs. Yes, i can't be more lazy, they are cool AF programs that i think i want in my system";
  };

  config = lib.mkIf config.useful.enable {
    home.packages = with pkgs; [
      just
      tree
      devenv
      fastfetch

      # archives
      zip
      unzip

      # utils
      ripgrep # recursively searches a directory for a regex pattern
      jq # parses JSON
      yq-go # yaml processor
      eza # ls replacement
      fzf # fuzzy finder

      # misc
      cowsay
      file
      which
      gnused
      gnutar
      gawk
      zstd
      gnupg

      # productivity
      glow # markdown previewer in terminal

      # provides the npins utility
      npins

      # infrastructure
      opentofu
      mysql84 # MySQL CLI client
      postgresql # psql client
      mosquitto # MQTT clients (mosquitto_pub, mosquitto_sub)

      # Python
      python3

      # JavaScript
      bun
    ];
  };
}
