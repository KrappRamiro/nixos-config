{
  lib,
  config,
  pkgs,
  ...
}:
let
  # The personal GitHub account, and the owners whose repos use it: the
  # account itself and the club-vanta organization the user administers.
  personalUser = "KrappRamiro";
  personalOwners = [
    personalUser
    "club-vanta"
  ];
  argPatterns = lib.concatMapStringsSep " | " (o: "${o}/* | *=${o}/* | *[:/]${o}/*") personalOwners;
  urlPatterns = lib.concatMapStringsSep " | " (o: "*[:/]${o}/*") personalOwners;

  # gh only has one active account per host. This wrapper picks the
  # account per repo instead: if the command targets a repo owned by one
  # of personalOwners (via an argument like `-R club-vanta/x` or the
  # current repo's origin), it runs with ${personalUser}'s token. Everything
  # else uses whatever account is active. An explicit GH_TOKEN is always
  # respected, and `gh auth` is left alone so login/switch/status behave
  # normally, except `gh auth git-credential`: git runs the credential
  # helper from inside the repo, so HTTPS remotes get the right account too.
  ghWrapped = pkgs.symlinkJoin {
    name = "gh-per-repo-account";
    paths = [ pkgs.gh ];
    meta.mainProgram = "gh";
    postBuild = ''
      rm $out/bin/gh
      cat > $out/bin/gh <<'EOF'
      #!${pkgs.runtimeShell}
      real=${pkgs.gh}/bin/gh
      if [ -z "''${GH_TOKEN:-}" ] && { [ "''${1:-}" != auth ] || [ "''${2:-}" = git-credential ]; }; then
        personal=0
        for arg in "$@"; do
          case "$arg" in
            ${argPatterns}) personal=1 ;;
          esac
        done
        if [ "$personal" = 0 ] && url=$(${pkgs.git}/bin/git remote get-url origin 2>/dev/null); then
          case "$url" in ${urlPatterns}) personal=1 ;; esac
        fi
        if [ "$personal" = 1 ] && token=$("$real" auth token -u ${personalUser} 2>/dev/null); then
          export GH_TOKEN="$token"
        fi
      fi
      exec "$real" "$@"
      EOF
      chmod +x $out/bin/gh
    '';
  };
in
{
  options = {
    gh.enable = lib.mkEnableOption "Enables GitHub CLI (gh)";
  };

  config = lib.mkIf config.gh.enable {
    programs.gh = {
      enable = true;
      package = ghWrapped;
      settings.git_protocol = "ssh";
    };
  };
}
