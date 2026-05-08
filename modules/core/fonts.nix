{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.fonts.dpi = lib.mkOption {
    type = lib.types.nullOr lib.types.int;
    default = null;
    description = "Force a specific DPI for xserver. Null means no override (use auto-detection).";
  };

  config = {
    services.xserver.dpi = lib.mkIf (config.fonts.dpi != null) config.fonts.dpi;
    #  search fonts with
    # fc-list : family style | less
    fonts = {
      packages = with pkgs; [
        dejavu_fonts
        fira-code
        fira-code-symbols
        font-awesome
        jetbrains-mono
        nerd-fonts.jetbrains-mono
        nerd-fonts.symbols-only # Full Nerd Font icon set (MDI, Devicons, etc.) — used as fallback for waybar/wlogout glyphs
        material-icons
        nerd-fonts.im-writing
        nerd-fonts.blex-mono
        nerd-fonts.fira-code
        noto-fonts
        noto-fonts-color-emoji
        noto-fonts-cjk-sans
        noto-fonts-cjk-serif
        noto-fonts-monochrome-emoji
        powerline-fonts
        roboto
        roboto-mono
        symbola
        terminus_font
      ];

      fontconfig = {
        enable = true;

        antialias = true;
        hinting = {
          enable = true;
          autohint = false; # Preferred to use the font's own hinting
          style = "slight"; # Try "slight" or "none" for your resolution
        };

        subpixel = {
          rgba = "rgb"; # Standard for most LCD/LED ultrawides
          lcdfilter = "default";
        };
        defaultFonts = {
          monospace = [ "FiraCode Nerd Font" ];
          emoji = [ "Noto Color Emoji" ];
        };
      };
    };
  };
}
