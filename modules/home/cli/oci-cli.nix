{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    oci = {
      enable = lib.mkEnableOption "the Oracle Cloud Infrastructure CLI (oci) and the Oracle MCP server for Claude Code";

      profile = lib.mkOption {
        type = lib.types.str;
        default = "krappramiro";
        description = "Profile in ~/.oci/config used by default by the oci CLI and the oci MCP server.";
      };
    };
  };

  # Only the CLI is declarative. Credentials and profiles live in ~/.oci
  # (written by `oci session authenticate`), outside this repo. The MCP
  # server that reads them is declared in claude.nix.
  config = lib.mkIf config.oci.enable {
    home.packages = [ pkgs.oci-cli ];

    # Defaults for every `oci` command, so `--profile` and `--auth` can be
    # left out. The profile was created with `oci session authenticate`,
    # which uses a browser login and an expiring session token; refresh it
    # with `oci session refresh` or log in again.
    home.sessionVariables = {
      OCI_CLI_PROFILE = config.oci.profile;
      OCI_CLI_AUTH = "security_token";
    };
  };
}
