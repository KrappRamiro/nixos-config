{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.clipboard;
  cliphist = config.services.cliphist.package;

  # Clipboard history picker. cliphist stores every copy, text or image;
  # this lists them in rofi, newest first, with a thumbnail for images, and
  # puts the chosen entry back on the clipboard.
  picker = pkgs.writeShellApplication {
    name = "clipboard-history";
    runtimeInputs = [
      cliphist
      pkgs.rofi
      pkgs.wl-clipboard
      pkgs.procps
    ];
    text = ''
      # Opening it again (pill click or key) closes it.
      if pgrep -f 'rofi -dmenu -p Portapapeles' > /dev/null; then
        pkill -f 'rofi -dmenu -p Portapapeles' || true
        exit 0
      fi

      # Thumbnails are decoded once and kept per entry id; ids no longer in
      # the history are removed.
      thumbs="''${XDG_RUNTIME_DIR:-/tmp}/clipboard-history-thumbs"
      mkdir -p "$thumbs"
      declare -A keep

      choice=$(
        cliphist list | while IFS= read -r line; do
          id=''${line%%$'\t'*}
          if [[ $line =~ ^[0-9]+$'\t'\[\[\ binary\ data.*\ (png|jpg|jpeg|bmp|webp)\  ]]; then
            file="$thumbs/$id.''${BASH_REMATCH[1]}"
            [ -s "$file" ] || printf '%s\t' "$id" | cliphist decode > "$file"
            printf '%s\0icon\x1f%s\n' "$line" "$file"
          else
            printf '%s\n' "$line"
          fi
        done | rofi -dmenu -p Portapapeles -i -no-custom -show-icons \
          -display-columns 2 -display-column-separator $'\t' \
          -theme-str 'window { width: 760px; } listview { lines: 9; } element-icon { size: 56px; } entry { placeholder: "Buscar en el historial..."; }'
      ) || true

      while IFS= read -r line; do keep[''${line%%$'\t'*}]=1; done < <(cliphist list)
      for file in "$thumbs"/*; do
        [ -e "$file" ] || continue
        name=''${file##*/}
        [ -n "''${keep[''${name%.*}]:-}" ] || rm -f "$file"
      done

      [ -n "$choice" ] || exit 0
      printf '%s' "$choice" | cliphist decode | wl-copy
    '';
  };

  # Right click on the pill: forget everything.
  wipe = pkgs.writeShellApplication {
    name = "clipboard-history-wipe";
    runtimeInputs = [
      cliphist
      pkgs.wl-clipboard
    ]
    ++ lib.optional config.osd.enable config.services.swayosd.package;
    text = ''
      cliphist wipe
      wl-copy --clear
      rm -rf "''${XDG_RUNTIME_DIR:-/tmp}/clipboard-history-thumbs"
      ${
        if config.osd.enable then
          ''swayosd-client --custom-icon edit-clear-all-symbolic --custom-message "Historial del portapapeles borrado"''
        else
          ''echo "Historial del portapapeles borrado"''
      }
    '';
  };
in
{
  options.clipboard = {
    enable = lib.mkEnableOption "clipboard history for text and images (cliphist), with a rofi picker and a waybar pill";

    pickerCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${picker}/bin/clipboard-history";
      description = "Command that opens the history picker. Used by the waybar pill.";
    };

    wipeCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${wipe}/bin/clipboard-history-wipe";
      description = "Command that clears the history. Used by the waybar pill.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Two watchers run as user services: one stores text, one stores images.
    services.cliphist = {
      enable = true;
      allowImages = true;
      extraOptions = [
        "-max-items"
        "300"
      ];
    };

    home.packages = [
      picker
      pkgs.wl-clipboard
    ];

    # mkOptionDefault, same as sway.nix: a plain definition would take
    # priority over sway.nix's bindings and replace all of them.
    wayland.windowManager.sway.config.keybindings =
      let
        mod = config.wayland.windowManager.sway.config.modifier;
      in
      lib.mkOptionDefault {
        "${mod}+Shift+v" = "exec ${picker}/bin/clipboard-history";
      };
  };
}
