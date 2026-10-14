{pkgs, ...}: {
  # Define a user account. Don't forget to set a password with ‘passwd’.
  # User-specific packages are managed via Home Manager (see ../home/).
  users.users.krapp = {
    isNormalUser = true;
    description = "Ramiro Krapp";
    extraGroups = ["networkmanager" "wheel" "video" "dialout" "input"];
    shell = pkgs.zsh;
  };

  # Passwordless sudo for krapp, scoped to the sudo-calling recipes in the
  # justfile, so tools like Claude Code can run them non-interactively.
  security.sudo.extraRules = [
    {
      users = ["krapp"];
      commands = [
        {command = "${pkgs.nixos-rebuild-ng}/bin/nixos-rebuild"; options = ["NOPASSWD"];}
        {command = "${pkgs.nixVersions.stable}/bin/nix-collect-garbage"; options = ["NOPASSWD"];}
        {command = "${pkgs.fprintd}/bin/fprintd-enroll"; options = ["NOPASSWD"];}
        {command = "${pkgs.tlp}/bin/tlp"; options = ["NOPASSWD"];}
        {
          command = "${pkgs.coreutils}/bin/tee /sys/class/power_supply/BAT0/charge_behaviour";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];
}
