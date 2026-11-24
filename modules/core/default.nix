{ ... }: {
  imports = [
    ./audio.nix
    ./base.nix
    ./bluetooth.nix
    ./boot.nix
    ./coolercontrol.nix
    ./ddc.nix
    ./envfs.nix
    ./fingerprint-scanner.nix
    ./fonts.nix
    ./i18n.nix
    ./networking.nix
    ./nix.nix
    ./oom.nix
    ./qmk-via.nix
    ./services.nix
    ./unfree-firmware.nix
    ./users.nix
    ./nix-ld.nix
    ./virtualisation.nix
    ./wayland.nix
  ];
}
