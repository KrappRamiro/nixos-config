{ ... }: {
  imports = [
    ./audio.nix
    ./battery-beep.nix
    ./bluetooth.nix
    ./boot.nix
    ./coolercontrol.nix
    ./envfs.nix
    ./fingerprint-scanner.nix
    ./fonts.nix
    ./i18n.nix
    ./networking.nix
    ./oom.nix
    ./qmk-via.nix
    ./reduce-disk-usage.nix
    ./services.nix
    ./fstrim.nix
    ./unfree-firmware.nix
    ./users.nix
    ./nix-ld.nix
    ./virtualisation.nix
    ./wayland.nix
  ];
}
