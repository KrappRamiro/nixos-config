{ pkgs, ... }: {
  environment.systemPackages = with pkgs; [
    wget
    git
    gcc
    dmidecode # RAM, BIOS and board details (needs root)
  ];

  # Force apps to use Wayland
  environment.sessionVariables = {
    # https://www.reddit.com/r/NixOS/comments/1qct2k7/comment/nzqrzcu/?context=3
    NIXOS_OZONE_WL = "1";

    # Forces Electron apps to use Wayland
    ELECTRON_OZONE_PLATFORM_HINT = "auto";
  };

  # --- Home Manager ---
  # Each host sets `home-manager.users.krapp` to its own home.nix.
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    # On file collisions (e.g. Claude Code writing into a Home-Manager-managed
    # path like ~/.claude/skills/claude-code-home-manager while it's running
    # during a switch), back up the conflicting file instead of hard-failing
    # the whole activation.
    backupFileExtension = "backup";
    overwriteBackup = true;
  };

  # When adding a new shell, always enable the shell system-wide, even if it's
  # already enabled in your Home Manager configuration, otherwise it won't
  # source the necessary files.
  # See https://nixos.wiki/wiki/Command_Shell
  programs.zsh.enable = true;

  security = {
    # See https://drakerossman.com/blog/wayland-on-nixos-confusion-conquest-triumph
    polkit.enable = true;

    # Veila lock screen requires a PAM service for password authentication.
    # Without this, the lock screen starts but rejects the correct password.
    pam.services.veila = { };

    pam.loginLimits = [
      {
        domain = "*";
        type = "soft";
        item = "nofile";
        value = "65536";
      }
      {
        domain = "*";
        type = "hard";
        item = "nofile";
        value = "65536";
      }
    ];
  };

}
