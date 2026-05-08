{
  lib,
  config,
  pkgs,
  ...
}: {
  options = {
    screenshotin.enable = lib.mkEnableOption "Enables screenshotin, a custom screenshot tool";
  };

  config = lib.mkIf config.screenshotin.enable {
    home.packages = [
      (pkgs.writeShellScriptBin "screenshotin" ''
        grim -g "$(slurp)" - | swappy -f -
      '')
    ];

    home.file = {
      ".config/swappy/config".text = ''
        [Default]
        save_dir=${config.home.homeDirectory}/Pictures/Screenshots
        save_filename_format=swappy-%Y%m%d-%H%M%S.png
        show_panel=false
        line_size=5
        text_size=20
        text_font=Ubuntu
        paint_mode=brush
        early_exit=true
        fill_shape=false
      '';
    };
  };
}
