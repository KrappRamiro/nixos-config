{
  lib,
  config,
  pkgs,
  ...
}:
{
  options.steam = {
    enable = lib.mkEnableOption "Enables Steam game client";
    # On NixOS, Steam comes from `programs.steam` in configuration.nix.
    # On a non-NixOS host the Nix build of Steam can't get 32-bit OpenGL/Vulkan (nixGL and targets.genericLinux.gpu are 64-bit only),
    # so it installs Flathub's Steam instead, which ships its own 32- and 64-bit Mesa.
    flatpak.enable = lib.mkEnableOption "Steam from Flathub, for non-NixOS hosts (needs flatpak and the flathub remote)";
    jackboxUtility.enable = lib.mkEnableOption "Jackbox Utility, which installs translations and fixes into the Jackbox games found in Steam";
    wormsWmdFix.enable = lib.mkEnableOption "the libraries that Worms W.M.D needs to start, for NixOS hosts (the Steam Flatpak can't see /nix)";
  };

  # TODO (2026-12-22), pending cleanup of this module for the Flatpak mode (ubuntu-gocloud):
  #
  # 1. The "REMINDER" block below is NixOS-only (proton-ge-bin, gamescope and gamemode from configuration.nix).
  #    Flatpak Steam needs Flathub extensions instead:
  #      - Proton GE: com.valvesoftware.Steam.CompatibilityTool.Proton-GE (shows up in Steam as "Proton GE (flatpak)").
  #      - gamescope: com.valvesoftware.Steam.Utility.gamescope.
  #      - MangoHud: org.freedesktop.Platform.VulkanLayer.MangoHud.
  #    Install them from the same activation as Steam.
  #    One user report says the Proton-GE extension can target a different runtime branch than Steam and then fail: check with `flatpak info` after installing.
  #    Another (dated) report says Flatpak gamescope works with Flatpak Proton but not with Steam's bundled Proton.
  # 2. `programs.mangohud` and `pkgs.bottles` are also installed in Flatpak mode, where they don't help:
  #    host MangoHud is invisible inside the sandbox, and nixpkgs Bottles probably has the same missing 32-bit GL as nixpkgs Steam (not tested).
  #    Skip both when steam.flatpak.enable is on.
  # 3. Split the comments into a NixOS part and a Flatpak part; the Flatpak notes above the activation are mixed with the rest.
  # 4. README.md, "Gaming", still says Steam is thinkpad-only: add the ubuntu-gocloud Flatpak setup.
  # 5. Document native Wayland for games (games under XWayland are stretched and blurry on a fractional-scale output):
  #      - Proton games: launch option `PROTON_ENABLE_WAYLAND=1 %command%`. Needs a Proton build that supports it (GE-Proton, recent Proton).
  #        The Steam Flatpak already has the wayland socket (`flatpak info --show-permissions com.valvesoftware.Steam`).
  #        Experimental: breaks the Steam overlay, some games still open under XWayland, controller issues reported.
  #        `PROTON_ENABLE_HDR=1` needs it too.
  #      - Native Linux games don't use Proton; SDL games may take `SDL_VIDEODRIVER=wayland %command%`, depending on the game.
  #      - Check it: with the game open, `swaymsg -t get_tree` shows the window's `shell`: `xdg_shell` is native Wayland, `xwayland` is X11.
  #    Sources: discuss.cachyos.org threads on PROTON_ENABLE_WAYLAND, the GE-Proton wiki (Modification page),
  #    github.com/flathub/com.valvesoftware.Steam.CompatibilityTool.Proton-GE, discourse.flathub.org (gamescope with Flatpak Steam).
  config = lib.mkIf config.steam.enable {
    # Installs the app per user if missing; updates come from `flatpak update`.
    # A failed install (no network) only warns, so it never breaks a switch.
    # The first launch downloads the client (about 500 MB) with no window: launch it once and wait, or several instances fight over the same folder.
    # Logs: ~/.var/app/com.valvesoftware.Steam/.local/share/Steam/logs (console-linux.txt, transport_client.txt, webhelper*.txt).
    # Host gamescope, gamemode and mangohud are not visible inside the sandbox; launch options that call them need their Flathub extensions.
    # Steam is an X11 app: on an output with a fractional scale, sway stretches it and it looks blurry (sway 1.12 has no option to avoid it).
    home.activation.steamFlatpak = lib.mkIf config.steam.flatpak.enable (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if ! ${pkgs.flatpak}/bin/flatpak --user info com.valvesoftware.Steam >/dev/null 2>&1; then
          run ${pkgs.flatpak}/bin/flatpak --user install --noninteractive flathub com.valvesoftware.Steam \
            || warnEcho "Steam Flatpak install failed; rerun the switch or: flatpak --user install flathub com.valvesoftware.Steam"
        fi
      ''
    );

    # Worms W.M.D (native Linux build from 2016) needs two libraries to start, and both links go in the game's own lib/ folder, which it searches first:
    #   - libwavpack.so.1: its bundled ffmpeg needs it, but neither the game nor the Steam runtime includes it.
    #     Without it the game exits with "error while loading shared libraries: libwavpack.so.1".
    #   - libstdc++.so.6: the bundled copy is too old for the current Mesa driver, so OpenGL fails to load and the game segfaults.
    #     The loader looks in glibc-hwcaps/x86-64-v2/ before lib/ itself, so this link wins without replacing the game's file, which Steam would restore.
    xdg.dataFile = lib.mkIf config.steam.wormsWmdFix.enable (
      let
        gameLib = "Steam/steamapps/common/WormsWMD/lib";
      in
      {
        "${gameLib}/libwavpack.so.1".source = "${lib.getLib pkgs.wavpack}/lib/libwavpack.so.1";
        "${gameLib}/glibc-hwcaps/x86-64-v2/libstdc++.so.6".source =
          "${lib.getLib pkgs.stdenv.cc.cc}/lib/libstdc++.so.6";
      }
    );

    programs.mangohud = {
      enable = true;
      package = pkgs.mangohud;
    };

    # REMINDER, manual steps in Steam (also in README.md, "Gaming"):
    #   1. Restart Steam after a deploy that changes Proton GE.
    #   2. Steam > Settings > Compatibility > Default compatibility tool:
    #      pick "GE-Proton" (proton-ge-bin, no version number in the name).
    #      Per game instead: game Properties > Compatibility.
    #   3. Per game, launch options, for example:
    #        gamescope -f -- gamemoderun %command%
    #
    # Steam, Proton GE, gamemode and gamescope come from `programs.*` in the
    # host's configuration.nix: they need system-level 32-bit graphics, udev
    # rules or capabilities, and a copy here would be a second one on PATH.
    #
    # gamescope: Valve's nested Wayland compositor for games.
    # Useful on Sway (tiling WM) and for FSR upscaling to save battery.
    # Set per-game in Steam launch options, not globally.
    #
    # HOW TO USE:
    #   Basic (fixes fullscreen/tiling issues):
    #     gamescope -f -- %command%
    #
    #   Force resolution + fullscreen:
    #     gamescope -W 1920 -H 1200 -f -- %command%
    #
    #   FSR upscaling (render at lower res, upscale to native, good for battery):
    #     gamescope -W 1920 -H 1200 -w 1280 -h 720 -F fsr -f -- %command%
    #
    #   Cap frame rate (battery/heat savings):
    #     gamescope -r 30 -f -- %command%
    #
    #   Combined (FSR + frame cap + MangoHud overlay):
    #     gamescope -W 1920 -H 1200 -w 1280 -h 720 -F fsr -r 30 -f -- mangohud %command%
    #
    #   With gamemode:
    #     gamescope -f -- gamemoderun %command%
    home.packages = [
      # Wine prefix manager for Windows programs that don't come from Steam.
      pkgs.bottles
    ]
    ++ lib.optional config.steam.jackboxUtility.enable (
      pkgs.callPackage ../../../pkgs/jackbox-utility.nix { }
    );
  };
}
