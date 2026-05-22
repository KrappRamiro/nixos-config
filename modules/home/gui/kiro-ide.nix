{ lib, config, ... }: {
  options.kiro = {
    enable = lib.mkEnableOption "Kiro IDE";
    noSandbox = lib.mkEnableOption ''
      Disable the Chromium sandbox.
      On non-NixOS, Kiro's bundled chrome-sandbox binary can't be given
      the SUID root ownership it requires (the Nix store is read-only). This causes:
        FATAL: The SUID sandbox helper binary was found, but is not configured
        correctly ... chrome-sandbox is owned by root and has mode 4755.
      Enable this on Ubuntu/non-NixOS hosts to fix that error.
    '';
  };

  config = lib.mkIf config.kiro.enable {
    programs.kiro = {
      enable = true;
      mutableExtensionsDir = true;
      argvSettings = lib.mkIf config.kiro.noSandbox {
        "no-sandbox" = true;
      };
    };
  };
}
