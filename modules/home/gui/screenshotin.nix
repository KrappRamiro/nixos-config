{
  lib,
  config,
  pkgs,
  ...
}: {
  options.screenshotin = {
    enable = lib.mkEnableOption "Enables screenshotin, a custom screenshot tool";
    debug = lib.mkEnableOption "Log execution details to /tmp/screenshotin-debug.log";
  };

  config = lib.mkIf config.screenshotin.enable {
    home.packages = [
      pkgs.grim
      pkgs.slurp
      pkgs.swappy
      pkgs.wl-clipboard
      (pkgs.writeShellScriptBin "screenshotin" ''
        ${if config.screenshotin.debug then ''
          _LOG=/tmp/screenshotin-debug.log
          _debug() { printf '[%s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z')" "$1" "$2" >> "$_LOG"; }
          _debug "screenshotin" "Starting"
        '' else ''
          _debug() { :; }
        ''}

        INFILE=$(mktemp --suffix=.png)
        OUTFILE=$(mktemp --suffix=.png)
        _debug "screenshotin" "Temp files: in=$INFILE out=$OUTFILE"

        _debug "slurp" "Waiting for area selection"
        AREA=$(${pkgs.slurp}/bin/slurp)
        SLURP_EXIT=$?
        if [ $SLURP_EXIT -ne 0 ]; then
          _debug "slurp" "Cancelled or failed (exit $SLURP_EXIT)"
          rm -f "$INFILE" "$OUTFILE"
          exit 1
        fi
        _debug "slurp" "Area selected: $AREA"

        _debug "grim" "Capturing screenshot"
        ${pkgs.grim}/bin/grim -g "$AREA" "$INFILE"
        GRIM_EXIT=$?
        _debug "grim" "Exit $GRIM_EXIT, $(stat -c%s "$INFILE") bytes"
        [ $GRIM_EXIT -ne 0 ] && { rm -f "$INFILE" "$OUTFILE"; exit 1; }

        _debug "swappy" "Opening annotation tool"
        ${pkgs.swappy}/bin/swappy -f "$INFILE" -o "$OUTFILE"
        _debug "swappy" "Exit $?, output $(stat -c%s "$OUTFILE" 2>/dev/null || echo 0) bytes"

        if [ -s "$OUTFILE" ]; then
          _debug "wl-copy" "Copying image/png to clipboard"
          ${pkgs.wl-clipboard}/bin/wl-copy --type image/png < "$OUTFILE"
          _debug "wl-copy" "Exit $?"
        else
          _debug "screenshotin" "OUTFILE empty — swappy exited without saving"
        fi

        rm -f "$INFILE" "$OUTFILE"
        _debug "screenshotin" "Done"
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
