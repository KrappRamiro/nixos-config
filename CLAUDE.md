# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Build and switch (uses .machine-name to pick the host: "desktop" or "thinkpad")
just deploy

# Build with verbose output for debugging
just debug

# Update all flake inputs
just update
```

The `--impure` flag is passed in `justfile` because home-manager won't install unfree software otherwise.

## Architecture

NixOS flake config for two hosts: `desktop` and `thinkpad`, both for user `krapp`. The justfile reads `.machine-name` (a one-line file at the repo root) to decide which host to build, so the same repo is checked out on both machines.

**Flake inputs:** `nixpkgs` (tracking `nixos-unstable`), `home-manager`, a local `krappvim` flake, `nur`, and `claude-plugins-official` (used as a marketplace source for Claude Code).

### Module hierarchy

```
hosts/
  desktop/
    configuration.nix   # System entrypoint — imports core, drivers, nix modules; enables home-manager
    home.nix            # Home Manager entrypoint — enables/disables all home modules via options
  thinkpad/
    configuration.nix   # ThinkPad-specific: TLP, fingerprint, mic LED udev, steam
    home.nix            # Same shape as desktop, with steam + swayidle/swaylock enabled

modules/
  core/               # NixOS system config (audio, boot, fonts, networking, users, wayland…)
  drivers/            # AMD GPU, hardware clock
  nix/                # System-level programs: pgadmin, typst, doctl, vlc, calibre-kindle
  home/               # Home Manager modules, all imported via home/default.nix
    cli/              # CLI tools (git, zsh, docker, k8s, aws-cli, claude, direnv…)
    gui/              # GUI apps (sway, waybar, alacritty, firefox, chromium, rofi, mako…)
```

### Module pattern

Every home module follows the same pattern — define an option, gate config behind it:

```nix
{ lib, config, pkgs, ... }: {
  options.mymodule.enable = lib.mkEnableOption "...";
  config = lib.mkIf config.mymodule.enable {
    # home-manager config here
  };
}
```

Modules are toggled in `hosts/<host>/home.nix` (e.g. `claude.enable = true`). All home modules are imported unconditionally in `modules/home/default.nix`; the enable flags control whether they activate.

### Rust development

There are no system-wide or home-wide Rust modules. All Rust development is done per-project via `devenv` + `direnv`. If you ever need a global `rustup` for `cargo install <tool>`, add it back to `modules/home/cli/useful.nix` — but the default is "no global Rust toolchain."

### Installing Claude Code plugins declaratively

Reference: [Home Manager `programs.claude-code` options](https://nix-community.github.io/home-manager/options/home-manager/programs/claude-code.html) (covers `mcpServers`, `marketplaces`, `settings`, `rules`, `plugins`, and the rest of the module surface).

Claude Code's `settings.json` is managed by Home Manager as a read-only Nix store symlink, so the interactive plugin installer in the Claude Code UI fails with `EROFS: read-only file system`. Plugins must be installed declaratively.

The correct pattern (discovered from https://github.com/nix-community/home-manager/pull/8934#issuecomment-4172699593) is:

1. Add the plugin marketplace repo as a flake input in `flake.nix` (with `flake = false` since it's not a Nix flake):
```nix
claude-plugins-official = {
  url = "github:anthropics/claude-plugins-official";
  flake = false;
};
```

2. In `modules/home/cli/claude.nix`, reference the marketplace via `marketplaces` and enable specific plugins by name via `settings.enabledPlugins`. **Do not name the `marketplaces` key `claude-plugins-official`** (or any other name Anthropic reserves for its own marketplaces) — Claude Code's `/plugin` command only trusts those reserved names when the registered source is a live GitHub reference under the `anthropics` org, but Home Manager always registers marketplaces as a local `directory` source pointing at the fetched `/nix/store` path, discarding the GitHub provenance. A reserved name here always fails with an "untrusted source" error. Use a non-reserved key instead:
```nix
programs.claude-code = {
  marketplaces = {
    claude-plugins-official-nix = inputs.claude-plugins-official;
  };
  settings = {
    enabledPlugins = {
      "rust-analyzer-lsp@claude-plugins-official-nix" = true;
    };
  };
};
```

The `"plugin-name@marketplace-name"` syntax is how Claude Code resolves which plugin to load from which marketplace. The `inputs` variable is already available in all home modules because `flake.nix` passes it via `home-manager.extraSpecialArgs = { inherit inputs; }`.

To update the marketplace to its latest commit, run `just update` — no manual hash management needed.

#### Workflow: installing a plugin on request

When asked to install one or more Claude Code plugins by name (e.g. "install the plugins frontend-design and gopls-lsp"), do **not** point the user at the interactive `/plugin` UI — it always fails with the `EROFS` error described above. Instead:

1. Confirm the plugin's directory name and marketplace. For plugins from `claude-plugins-official`, the directory name is the `plugins/<name>` folder in that repo (e.g. `plugins/frontend-design`); if unsure, check the repo or ask the user.
2. If the marketplace isn't already a flake input, add it in `flake.nix` (`flake = false`) and register it under `programs.claude-code.marketplaces` in `modules/home/cli/claude.nix`, using a name that isn't reserved for Anthropic (see the naming rule above).
3. Add `"<plugin-dir-name>@<marketplace-key>" = true;` to `programs.claude-code.settings.enabledPlugins` in `modules/home/cli/claude.nix`.
4. Run `just deploy` to build and activate.
