{ pkgs, ... }: {
  # Define a user account. Don't forget to set a password with ‘passwd’.
  # User-specific packages are managed via Home Manager (see ../home/).
  users.users.krapp = {
    isNormalUser = true;
    description = "Ramiro Krapp";
    extraGroups = [
      "networkmanager"
      "wheel"
      "video"
      "dialout"
      "input"
    ];
    shell = pkgs.zsh;
    # Public keys allowed to log in over SSH (sshd takes no passwords, see
    # services.nix). One line per machine that should be able to connect:
    # paste its ~/.ssh/id_ed25519.pub here, without the trailing comment
    # if that holds an email address.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAVTEbUxbrhUFLucaaONr8m0uGF4tqh4ly6lvNkM4KUP krapp@thinkpad"
    ];
  };

  # Passwordless sudo for krapp, scoped to the sudo-calling recipes in the
  # justfile, so tools like Claude Code can run them non-interactively.
  #
  # sudo matches the command path as resolved from PATH, without following
  # symlinks, so these must be the /run/current-system/sw/bin paths the
  # justfile actually hits, not the /nix/store paths they point to.
  security.sudo.extraRules =
    let
      bin = "/run/current-system/sw/bin";
    in
    [
      {
        users = [ "krapp" ];
        commands = [
          # SETENV so `just deploy` can pass NIXPKGS_ALLOW_UNFREE through sudo.
          {
            command = "${bin}/nixos-rebuild";
            options = [
              "NOPASSWD"
              "SETENV"
            ];
          }
          {
            command = "${bin}/nix-collect-garbage";
            options = [ "NOPASSWD" ];
          }
          {
            command = "${bin}/fprintd-enroll";
            options = [ "NOPASSWD" ];
          }
          {
            command = "${bin}/tlp";
            options = [ "NOPASSWD" ];
          }
          {
            command = "${bin}/tee /sys/class/power_supply/BAT0/charge_behaviour";
            options = [ "NOPASSWD" ];
          }
          # Read-only hardware report (RAM speed, BIOS), for tuning the
          # local models.
          {
            command = "${bin}/dmidecode";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];
}
