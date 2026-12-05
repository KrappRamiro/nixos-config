{ pkgs, ... }: {
  networking = {
    networkmanager.enable = true;
    firewall.allowedTCPPorts = [
      22
      5173
      8000
      8080
      # Mosquitto (fak-supporting): the ESP32 device reaches the broker over the LAN
      1883
    ];

    # Needed for ProtonVPN
    # see https://discourse.nixos.org/t/how-to-configure-and-use-proton-vpn-on-nixos/65837
    firewall.checkReversePath = false;
  };
  environment.systemPackages = with pkgs; [
    wireguard-tools
    proton-vpn
  ];
}
