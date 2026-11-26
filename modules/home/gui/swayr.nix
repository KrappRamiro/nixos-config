# swayr: sway's window tree as a rofi menu. F13 (the Keychron's Fn+F3,
# remapped in launcher.keychron.com) opens `swayr switch-to`: outputs,
# workspaces, containers with their layout, and windows, indented by depth.
# Picking an entry focuses it. Typing input that matches nothing runs it:
# `w:<name>` goes to that workspace, `s:<cmd>` runs a sway command.
# Other commands (steal, swap, quit, move) are in `swayr --help`.
{
  pkgs,
  lib,
  config,
  ...
}:
let
  p = config.theme.palette;
  home = config.home.homeDirectory;

  # rofi gets the window title so the key can close the menu again (like
  # the clipboard picker)
  rofiTitle = "swayr";

  # swayr resolves {app_icon} itself: it reads the app's .desktop file and
  # looks for <Icon>.svg/.png directly in these directories, without icon
  # theme lookup. The Gruvbox theme (gtk-theme.nix) goes first; hicolor in
  # the Nix profiles and Ubuntu's /usr/share cover apps the theme lacks.
  hicolor =
    root:
    map (s: "${root}/icons/hicolor/${s}/apps") [
      "scalable"
      "128x128"
      "64x64"
      "48x48"
    ];
  iconDirs = [
    "${pkgs.gruvbox-plus-icons}/share/icons/Gruvbox-Plus-Dark/apps/scalable"
  ]
  ++ hicolor "/etc/profiles/per-user/${config.home.username}/share"
  ++ hicolor "${home}/.nix-profile/share"
  ++ hicolor "/run/current-system/sw/share"
  ++ hicolor "/usr/share"
  ++ [ "/usr/share/pixmaps" ];

  # Opening it again closes it
  sway-windows = pkgs.writeShellApplication {
    name = "sway-windows";
    runtimeInputs = [
      config.programs.swayr.package
      pkgs.procps
    ];
    text = ''
      if pgrep -f 'rofi -dmenu -window-title ${rofiTitle}' > /dev/null; then
        pkill -f 'rofi -dmenu -window-title ${rofiTitle}' || true
        exit 0
      fi
      exec swayr switch-to
    '';
  };

  # [menu] and the other plain tables go through Nix. [format] is raw TOML
  # (extraConfig): rofi takes each entry's icon after "\0icon\x1f", and only
  # TOML's \u0000 escape can write that NUL; Nix strings cannot hold one.
  menu = {
    executable = lib.getExe pkgs.rofi;
    args = [
      "-dmenu"
      "-window-title"
      rofiTitle
      "-i"
      "-markup-rows"
      "-show-icons"
      "-p"
      "󰙅"
      # Same theme as the launcher (rofi-launcher.nix), wider and denser
      # for the tree; swayr fills {prompt} with what the command does
      "-theme-str"
      ''window { width: 960px; } listview { lines: 14; spacing: 2px; } element { padding: 5px 12px; } element-icon { size: 22px; } entry { placeholder: "{prompt}..."; }''
      "-mesg"
      "Enter: ir  ·  w:&lt;nombre&gt; workspace  ·  s:&lt;comando&gt; comando de sway"
    ];
  };
in
{
  options.swayr.enable = lib.mkEnableOption "swayr: sway's window tree in rofi, on F13 (Keychron Fn+F3)";

  config = lib.mkIf config.swayr.enable {
    programs.swayr = {
      enable = true;
      # swayrd tracks focus history; swayr cannot work without it
      systemd.enable = true;
      settings = {
        inherit menu;
        # A window must keep focus this long (ms) to move up in the
        # most-recently-used order, so passing through windows does not count
        focus.lockin_delay = 750;
      };
      # Colors from the palette (theme.nix), icons from the Nerd Font:
      # 󰍹 output, 󰕮 workspace,  container, 󰀦 urgent
      extraConfig = ''
        [format]
        indent = "     "
        html_escape = true
        output_format = "{indent}<span foreground='${p.blue}'><b>󰍹  {name}</b></span>"
        workspace_format = "{indent}<span foreground='${p.yellow}'><b>󰕮  Workspace {name}</b></span>  <span foreground='${p.aqua}' size='small'>{layout}</span>"
        container_format = "{indent}<span foreground='${p.dim}'>  {layout}</span>  <span foreground='${p.purple}' size='small'>{marks}</span>"
        window_format = "{indent}{urgency_start}<b>{app_name}</b>{urgency_end}  <span foreground='${p.dim}'>{title:{:.70}…}</span>  <span foreground='${p.purple}' size='small'>{marks}</span>\u0000icon\u001f{app_icon}"
        urgency_start = "<span foreground='${p.red}'>󰀦 "
        urgency_end = "</span>"
        fallback_icon = "${pkgs.gruvbox-plus-icons}/share/icons/Gruvbox-Plus-Dark/apps/scalable/application-default-icon.svg"
        icon_dirs = ${builtins.toJSON iconDirs}
      '';
    };

    # mkOptionDefault keeps sway.nix's bindings (a plain definition would
    # replace them all)
    wayland.windowManager.sway.config.keybindings = lib.mkOptionDefault {
      # xkb gives the F13 key (evdev KEY_F13) the keysym XF86Tools, not F13
      # (<FK13> in
      # https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/blob/master/symbols/inet)
      "XF86Tools" = "exec ${lib.getExe sway-windows}";
    };
  };
}
