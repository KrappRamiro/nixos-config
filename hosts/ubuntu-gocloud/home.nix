{ pkgs, inputs, ... }:
{
  home.username = "krapp";
  home.homeDirectory = "/home/krapp";
  home.stateVersion = "25.05";

  home.packages = [
    inputs.krappvim.packages.${pkgs.system}.default
  ];

  home.sessionVariables = {
    EDITOR = "kvim";
    NIXOS_OZONE_WL = "1";
  };

  programs.home-manager.enable = true;

  imports = [ ../../modules/home ];

  # CLI
  gh.enable = true;
  git.enable = true;
  k8s.enable = true;
  monitoring.enable = true;
  networking.enable = true;
  systools.enable = true;
  useful.enable = true;
  zsh.enable = true;
  eza.enable = true;
  tealdeer.enable = true;
  docker.enable = true;
  direnv.enable = true;
  npm.enable = true;
  awscli.enable = true;
  claude.enable = true;

  # GUI
  alacritty.enable = true;
  ghostty.enable = true;
  chromium.enable = true;
  firefox.enable = true;

  # Sway — desactivado por ahora, activar cuando confirmes que funciona en Ubuntu
  sway.enable = false;
  waybar.enable = false;
  rofi.enable = false;
  mako.enable = false;
  screenshotin.enable = false;
}
