{
  lib,
  config,
  inputs,
  ...
}:
{
  imports = [ inputs.nix-index-database.homeModules.nix-index ];

  options.nixIndex.enable = lib.mkEnableOption "nix-index with a prebuilt database, and comma";

  # `programs.nix-index-database.comma.enable` is declared by the imported
  # module, so it can only be set, never left to a default of ours.
  config = {
    # `, cowsay hi` runs a program without installing it.
    programs.nix-index-database.comma.enable = config.nixIndex.enable;

    # Typing a command that is not installed prints which package has it,
    # and `nix-locate bin/foo` searches by file.
    programs.nix-index = {
      inherit (config.nixIndex) enable;
      enableZshIntegration = config.nixIndex.enable;
    };
  };
}
