# One color scheme for the whole desktop, provided by Stylix.
#
# Stylix can restyle every program on its own (`autoEnable`). That stays
# off here: sway, waybar, SwayNC, SwayOSD and rofi keep their hand-written
# layouts and CSS, and only take their colors from `config.theme.palette`
# below, which reads the Stylix scheme. Changing `base16Scheme` recolors
# all of them at once. To let Stylix fully style one more program, turn on
# its target, as done for fzf.
{
  inputs,
  config,
  pkgs,
  lib,
  ...
}:
let
  c = config.lib.stylix.colors.withHashtag;
in
{
  imports = [ inputs.stylix.homeModules.stylix ];

  options.theme.palette = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    readOnly = true;
    description = "Named colors (as #rrggbb) for the modules that write their own CSS.";
  };

  config = {
    stylix = {
      enable = true;
      autoEnable = false;
      polarity = "dark";
      base16Scheme = "${pkgs.base16-schemes}/share/themes/gruvbox-dark-hard.yaml";
      targets.fzf.enable = true;
      # Colors only: fonts stay in ghostty.nix, stylix.fonts is not set.
      targets.ghostty = {
        enable = true;
        fonts.enable = false;
        opacity.enable = false;
      };
    };

    theme.palette = {
      base = c.base00; # window and pill background
      hover = c.base01; # hovered or selected row
      border = c.base02;
      text = c.base06;
      red = c.base08;
      orange = c.base09;
      yellow = c.base0A;
      green = c.base0B;
      aqua = c.base0C;
      blue = c.base0D;
      purple = c.base0E;
      # Gruvbox shades that a 16-color scheme has no slot for.
      surface = "#282828"; # input fields, one step lighter than base
      muted = "#7c6f64"; # inactive icons
      dim = "#a89984"; # secondary text
      mauve = "#cba6f7"; # accent of Veila's catppuccin theme (lock screen tint)
    };
  };
}
