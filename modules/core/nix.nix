_: {
  nixpkgs.config.allowUnfree = true;

  nix = {
    settings = {
      # Enable Flakes and the new Nix command-line tool
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = [
        "root"
        "krapp"
      ];
      # Raise substitution parallelism above the defaults (16 jobs / 25
      # connections) to make better use of ample CPU/bandwidth when
      # downloading pre-built packages from the binary cache.
      max-substitution-jobs = 64;
      http-connections = 128;
    };

    # Weekly garbage collection: drops system and user generations older
    # than two weeks, then every store path nothing refers to any more.
    # Without it each `just deploy` leaves a full generation behind forever.
    # See https://wiki.nixos.org/wiki/Storage_optimization
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    # Hard-link identical files in the store, on a timer. The per-build
    # variant (nix.settings.auto-optimise-store) slows every build down, so
    # the periodic pass is enough.
    optimise.automatic = true;
  };

  # Keep the boot menu short. Old generations themselves are removed by
  # the weekly garbage collection below.
  boot.loader.systemd-boot.configurationLimit = 10;

}
