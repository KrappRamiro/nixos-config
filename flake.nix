{
  description = "NixOS config for ramiro krapp's machines (desktop + thinkpad)";

  # ============================================================
  # INPUTS — external code we depend on
  # ============================================================
  inputs = {
    # The nixpkgs collection. We track unstable so we always get the
    # latest packages. Most things in this repo use packages from here.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # home-manager: lets us declare per-user config (dotfiles, shell, etc.)
    # alongside the system config.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Nix User Repository — community-maintained packages outside nixpkgs.
    nur.url = "github:nix-community/NUR";

    # My personal Neovim flake.
    krappvim.url = "github:KrappRamiro/krappvim";

    # Claude Code plugin marketplace. flake = false because the repo is
    # plain JSON, not a Nix flake. See modules/home/cli/claude.nix.
    claude-plugins-official = {
      url = "github:anthropics/claude-plugins-official";
      flake = false;
    };

    # CodSpeed's Claude Code plugin marketplace (performance testing/
    # benchmarking tools). Same reasoning as claude-plugins-official above.
    codspeed-claude-plugin = {
      url = "github:CodSpeedHQ/codspeed";
      flake = false;
    };

    # Jesse Vincent's Superpowers skills library marketplace.
    superpowers = {
      url = "github:obra/superpowers";
      flake = false;
    };

    # Veila: Wayland-first screen locker written in Rust.
    # Provides nixosModules.default and homeModules.default.
    veila = {
      url = "github:naurissteins/Veila";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # claude-mem: persistent memory / context compression plugin marketplace.
    claude-mem = {
      url = "github:thedotmack/claude-mem";
      flake = false;
    };

    # alirezarezvani/claude-skills: large multi-domain skills marketplace
    # (88 plugins across engineering, product, marketing, etc.).
    claude-skills = {
      url = "github:alirezarezvani/claude-skills";
      flake = false;
    };

    # nixGL: wraps nix-installed binaries with the system's OpenGL/Vulkan
    # libraries. Required for GUI apps (e.g. ghostty) on non-NixOS systems.
    # Temporarily pinned to the fork commit from
    # https://github.com/nix-community/nixGL/pull/227 (pcregrep -> pcre2grep),
    # because nixpkgs removed `pcre` and upstream nixGL no longer evaluates.
    # Switch back to "github:nix-community/nixGL" once that PR is merged.
    nixgl = {
      url = "github:happy-dude/nixGL/320297bd99179701d63e3670e64e636d6165afe2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Notion's official Claude Code plugin marketplace (Notion skills +
    # bundled Notion MCP server). Same reasoning as claude-plugins-official
    # above: plain JSON/skills repo, not a Nix flake.
    claude-code-notion-plugin = {
      url = "github:makenotion/claude-code-notion-plugin";
      flake = false;
    };

    # Cloudflare's official Claude Code plugin marketplace (Wrangler skill,
    # platform-guidance skills, /cloudflare:build-agent and
    # /cloudflare:build-mcp slash commands, plus a bundled Cloudflare MCP
    # server). Same reasoning as claude-plugins-official above.
    claude-code-cloudflare-plugin = {
      url = "github:cloudflare/skills";
      flake = false;
    };
  };

  # ============================================================
  # OUTPUTS — what this flake produces (the NixOS and Home Manager configs)
  # ============================================================
  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      krappvim,
      nur,
      ...
    }@inputs:
    let
      system = "x86_64-linux";

      # mkHost: helper that builds a NixOS configuration for one host.
      # Each host (desktop, thinkpad) just plugs its own configuration.nix
      # in here; the rest (overlays, home-manager wiring, system packages)
      # is shared.
      mkHost =
        hostname:
        nixpkgs.lib.nixosSystem {
          inherit system;
          # specialArgs makes `inputs` available inside any module
          # via the function arguments (e.g. { inputs, ... }: ...).
          specialArgs = { inherit inputs; };
          modules = [
            # Wire up home-manager as a NixOS module.
            inputs.home-manager.nixosModules.default

            # The host-specific entrypoint.
            ./hosts/${hostname}/configuration.nix

            # Shared configuration applied to every host: allowUnfree,
            # overlays, system packages, and the home-manager <-> flake bridge.
            (
              { pkgs, ... }:
              {
                # Pass `inputs` into home-manager modules too.
                home-manager.extraSpecialArgs = { inherit inputs; };

                nixpkgs.config.allowUnfree = true;

                # System-wide packages (independent from home-manager).
                environment.systemPackages = [
                  krappvim.packages.${system}.default
                ];

                # Overlays add or override packages in `pkgs`.
                nixpkgs.overlays = [
                  inputs.nur.overlays.default
                  (import ./overlays/ghostty-wuffs-fix.nix)
                  (import ./overlays/calibre-unrardll-fix.nix)
                  (import ./overlays/pyopenjtalk-plus-disable-test.nix)
                  (import ./overlays/speechd-python-bindings-fix.nix)
                  (import ./overlays/avrdude-no-docs.nix)
                  (import ./overlays/ltrace-no-check.nix)
                  (import ./overlays/pgadmin-no-importscheck.nix)
                ];
              }
            )
          ];
        };
      mkHome =
        homeFile:
        inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};
          # hace que inputs esté disponible en mis módulos
          extraSpecialArgs = { inherit inputs; };
          # la lista de archivos de config.
          modules = [
            homeFile
            {
              nixpkgs.config.allowUnfree = true;
              nixpkgs.overlays = [
                inputs.nur.overlays.default
                (import ./overlays/ghostty-wuffs-fix.nix)
                (import ./overlays/ltrace-no-check.nix)
                (import ./overlays/kiro-latest.nix)
              ];
            }
          ];
        };

    in
    {
      # --- Aca va nixosConfigurations y homeConfigurations , keywords que
      # convenciones de NixOS y Home Manager.
      # `nixos-rebuild` busca outputs.nixosConfigurations
      # `home-manager switch` busca outputs.homeConfigurations

      # Esto es cuando uso home-manager standalone (como en un Ubuntu)
      # Built on its own by `just claude-mem-hash` to refresh its hash.
      packages.${system}.claude-mem-node-modules =
        import ./pkgs/claude-mem-node-modules.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (nixpkgs) lib;
          inherit (inputs) claude-mem;
        };

      homeConfigurations = {
        # este `krapp` tiene que coincidir con el #krapp que uso en home-manager switch
        krapp = mkHome ./hosts/ubuntu-gocloud/home.nix;
      };

      # Esto es para cuando uso NixOS como sistema operativo
      nixosConfigurations = {
        # ============================================================
        # ADD YOUR HOST HERE
        # ============================================================
        # Each entry below maps a hostname to its `hosts/<name>/`
        # directory (must contain configuration.nix + home.nix +
        # hardware-configuration.nix). To add a new machine:
        #   1. Create hosts/<new-name>/ with the three files above.
        #   2. Add a line here:  <new-name> = mkHost "<new-name>";
        #   3. Put the hostname into .machine-name and run `just deploy`.
        # ============================================================
        desktop = mkHost "desktop";
        thinkpad = mkHost "thinkpad";
      };
    };
}
