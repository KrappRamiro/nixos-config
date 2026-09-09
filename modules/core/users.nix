{pkgs, ...}: {
  # Define a user account. Don't forget to set a password with ‘passwd’.
  # User-specific packages are managed via Home Manager (see ../home/).
  users.users.krapp = {
    isNormalUser = true;
    description = "Ramiro Krapp";
    extraGroups = ["networkmanager" "wheel" "video" "dialout" "input"];
    shell = pkgs.zsh;
  };
}
