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
        default = "DEFAULT";
        description = "Profile in ~/.oci/config used by default by the oci CLI and the oci MCP server.";
      };
    };
  };

  # Only the CLI is declarative. Credentials and profiles live in ~/.oci,
  # outside this repo. The profile uses an API key (`oci setup keys`, public
  # key uploaded in the Console), which never expires, so the CLI and the
  # MCP server keep working unattended. A session token from
  # `oci session authenticate` would need a browser login every day.
  # The MCP server that reads the profile is declared in claude.nix.
  config = lib.mkIf config.oci.enable {
    home.packages = [ pkgs.oci-cli ];

    # Defaults for every `oci` command, so `--profile` and `--auth` can be
    # left out.
    home.sessionVariables = {
      OCI_CLI_PROFILE = config.oci.profile;
      OCI_CLI_AUTH = "api_key";
    };
  };
}
