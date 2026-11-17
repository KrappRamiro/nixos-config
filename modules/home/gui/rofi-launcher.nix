{
  pkgs,
  lib,
  config,
  ...
}:
let
  p = config.theme.palette;
  # Gruvbox dark launcher, centered (matches waybar, SwayNC and SwayOSD).
  theme = pkgs.writeText "gruvbox-launcher.rasi" ''
    * {
      bg:       ${p.base};
      bg-alt:   ${p.surface};
      bg-sel:   ${p.hover};
      border:   ${p.border};
      fg:       ${p.text};
      fg-dim:   ${p.dim};
      accent:   ${p.yellow};

      background-color: transparent;
      text-color:       @fg;
      font:             "JetBrainsMono Nerd Font 12";
    }

    window {
      location:         center;
      anchor:           center;
      width:            640px;
      background-color: @bg;
      border:           2px solid;
      border-color:     @border;
      border-radius:    16px;
      padding:          16px;
    }

    mainbox {
      spacing:  12px;
      children: [ inputbar, message, listview ];
    }

    inputbar {
      background-color: @bg-alt;
      border-radius:    10px;
      padding:          10px 14px;
      spacing:          10px;
      children:         [ prompt, entry ];
    }
    prompt {
      text-color: @accent;
    }
    entry {
      placeholder:       "Buscar...";
      placeholder-color: @fg-dim;
      cursor:            text;
    }

    message {
      background-color: @bg-alt;
      border-radius:    10px;
      padding:          8px 14px;
    }

    listview {
      lines:        8;
      columns:      1;
      spacing:      4px;
      fixed-height: true;
      scrollbar:    false;
      cycle:        true;
    }

    element {
      padding:       8px 12px;
      spacing:       12px;
      border-radius: 10px;
      cursor:        pointer;
    }
    element normal.normal,
    element alternate.normal {
      background-color: transparent;
    }
    element selected.normal {
      background-color: @bg-sel;
      text-color:       @accent;
    }
    element-icon {
      size:   28px;
      cursor: inherit;
    }
    element-text {
      text-color:     inherit;
      vertical-align: 0.5;
      cursor:         inherit;
    }
  '';
in
{
  options = {
    rofi.enable = lib.mkEnableOption "Enables Rofi Launcher";
  };

  config = lib.mkIf config.rofi.enable {
    programs.rofi = {
      enable = true;
      package = pkgs.rofi;
      # A store path string; a bare derivation would be read as a theme attrset.
      theme = "${theme}";

      settings = {
        modi = "drun,filebrowser";
        show-icons = true;
        hover-select = true;
        terminal = "${config.programs.ghostty.package}/bin/ghostty";
        kb-cancel = "Escape";

        # Papirus is not installed; use the GTK icon theme (gtk-theme.nix).
        icon-theme = "Gruvbox-Plus-Dark";
        drun-display-format = "{name}";
        display-drun = " ";
        display-run = " ";
        display-filebrowser = " ";
      };
    };
  };
}
