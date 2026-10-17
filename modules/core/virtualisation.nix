{ ... }: {
  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
  virtualisation.docker = {
    # Disables the system wide Docker daemon, needed for rootless docker
    enable = false;

    rootless = {
      enable = true;
      setSocketVariable = true;
    };
    # Fix to `IPv4 forwarding is disabled. Networking will not work.`
  };
}
