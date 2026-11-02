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

# Apply Home Manager standalone on a non-NixOS machine (currently: ubuntu-gocloud)
just home-switch
```

The `--impure` flag is passed in `justfile` because home-manager won't install unfree software otherwise.

## Architecture

NixOS flake config for two NixOS hosts, `desktop` and `thinkpad`, plus a Home-Manager-only host, `ubuntu-gocloud` (a non-NixOS Ubuntu machine — system packages are Ubuntu's, this repo only manages the user environment via `homeConfigurations.krapp` in `flake.nix`). All three are for user `krapp`. The justfile reads `.machine-name` (a one-line file at the repo root) to decide which NixOS host `just deploy` builds; `just home-switch` always targets `homeConfigurations.krapp` regardless of `.machine-name`, so it's the right command on `ubuntu-gocloud`.

**Flake inputs:** `nixpkgs` (tracking `nixos-unstable`), `home-manager`, a local `krappvim` flake, `nur`, and `claude-plugins-official` (used as a marketplace source for Claude Code).

The local Claude marketplace lives at `modules/home/cli/claude_marketplace` and holds the `interactive-book` plugin, with tests run by `python3 -m unittest discover -s modules/home/cli/claude_marketplace/plugins/interactive-book/tests`.

### Module hierarchy

```
hosts/
  desktop/
    configuration.nix   # System entrypoint — imports core, drivers, nix modules; enables home-manager
    home.nix            # Home Manager entrypoint — enables/disables all home modules via options
  thinkpad/
    configuration.nix   # ThinkPad-specific: TLP, fingerprint, mic LED udev, steam
    home.nix            # Same shape as desktop, with steam + swayidle/swaylock enabled
  ubuntu-gocloud/
    home.nix            # No configuration.nix — non-NixOS host, Home Manager standalone only

modules/
  core/               # NixOS system config (audio, boot, fonts, networking, users, wayland…)
  drivers/            # AMD GPU, hardware clock
  nix/                # System-level programs: pgadmin, typst, doctl, vlc, calibre-kindle
  home/               # Home Manager modules, all imported via home/default.nix
    cli/              # CLI tools (git, zsh, docker, k8s, aws-cli, claude, direnv…)
    gui/              # GUI apps (sway, waybar, alacritty, firefox, chromium, rofi, mako…)
```

Modules are toggled in `hosts/<host>/home.nix` (e.g. `claude.enable = true`). All home modules are imported unconditionally in `modules/home/default.nix`; the enable flags control whether they activate.

### Rust development

There are no system-wide or home-wide Rust modules. All Rust development is done per-project via `devenv` + `direnv`. If you ever need a global `rustup` for `cargo install <tool>`, add it back to `modules/home/cli/useful.nix` — but the default is "no global Rust toolchain."
