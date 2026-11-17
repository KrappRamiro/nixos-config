{
  lib,
  config,
  pkgs,
  ...
}:
{
  options = {
    google-cloud.enable = lib.mkEnableOption "Enables the Google Cloud CLI (gcloud)";
  };

  # Only the CLI is declarative. gcloud writes its own state (login, active
  # project, region) to ~/.config/gcloud, so set those with `gcloud auth login`
  # and `gcloud config set`, not here.
  config = lib.mkIf config.google-cloud.enable {
    home.packages = [
      # gke-gcloud-auth-plugin lets kubectl authenticate to GKE clusters
      (pkgs.google-cloud-sdk.withExtraComponents [
        pkgs.google-cloud-sdk.components.gke-gcloud-auth-plugin
      ])
    ];
  };
}
