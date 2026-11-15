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

```bash
# Evaluate all three hosts, run deadnix and statix, and check formatting (no build, no switch)
just check

# Format every Nix file (nixfmt, through the flake's `formatter` output)
just fmt
```

Unfree packages are allowed through `nixpkgs.config.allowUnfree` (in `modules/core/nix.nix` for NixOS, in `mkHome` in `flake.nix` for standalone Home Manager), so no `--impure` or `NIXPKGS_ALLOW_UNFREE` is needed. Run `just check` before committing.

## Architecture

NixOS flake config for two NixOS hosts, `desktop` and `thinkpad`, plus a Home-Manager-only host, `ubuntu-gocloud` (a non-NixOS Ubuntu machine — system packages are Ubuntu's, this repo only manages the user environment via `homeConfigurations.krapp` in `flake.nix`). All three are for user `krapp`. The justfile reads `.machine-name` (a one-line file at the repo root) to decide which NixOS host `just deploy` builds; `just home-switch` always targets `homeConfigurations.krapp` regardless of `.machine-name`, so it's the right command on `ubuntu-gocloud`.

**Flake inputs:** `nixpkgs` (tracking `nixos-unstable`), `home-manager`, the `krappvim` Neovim flake, `nur`, `veila` (lock screen), `nixgl` (GL wrapper for the Ubuntu host), and several non-flake Claude Code plugin marketplaces (`claude-plugins-official`, `superpowers`, `claude-mem`, `claude-skills`, and others). Every flake input that has its own `nixpkgs` follows the root one, so the lock file holds a single nixpkgs.

The local Claude marketplace lives at `modules/home/cli/claude_marketplace` and holds the `interactive-book` plugin, with tests run by `python3 -m unittest discover -s modules/home/cli/claude_marketplace/plugins/interactive-book/tests`.

### Module hierarchy

```
hosts/
  desktop/
    configuration.nix   # System entrypoint: imports core, drivers, nix modules; host-specific settings only
    home.nix            # Home Manager entrypoint — enables/disables all home modules via options
  thinkpad/
    configuration.nix   # ThinkPad-specific: TLP, fingerprint, mic LED udev, steam
    home.nix            # Same shape as desktop, with steam + swayidle/swaylock enabled
  ubuntu-gocloud/
    home.nix            # No configuration.nix — non-NixOS host, Home Manager standalone only

modules/
  core/               # NixOS system config shared by every NixOS host (audio, boot, fonts, networking, users, wayland…)
                      #   base.nix: system packages, Home Manager wiring, zsh, PAM limits
                      #   nix.nix:  nix settings, allowUnfree, weekly GC and store optimisation
  drivers/            # AMD GPU
  nix/                # System-level programs: pgadmin, typst, doctl, vlc, calibre-kindle
  home/               # Home Manager modules, all imported via home/default.nix
    base.nix          # Settings shared by all three hosts (username, EDITOR, default browser)
    cli/              # CLI tools (git, zsh, docker, k8s, aws-cli, claude, direnv…)
    gui/              # GUI apps (sway, waybar, alacritty, firefox, chromium, rofi, swaync…)
```

Modules are toggled in `hosts/<host>/home.nix` (e.g. `claude.enable = true`). All home modules are imported unconditionally in `modules/home/default.nix`; the enable flags control whether they activate.

### Colors

Stylix (`modules/home/gui/theme.nix`) holds the color scheme. Its automatic styling is off; modules that write their own CSS or config (sway, waybar, swaync, osd, rofi) read named colors from `config.theme.palette` (for example `p.yellow`, `p.border`). Do not hardcode hex colors in modules: add a name to the palette instead.

### Rust development

There are no system-wide or home-wide Rust modules. All Rust development is done per-project via `devenv` + `direnv`. If you ever need a global `rustup` for `cargo install <tool>`, add it back to `modules/home/cli/useful.nix` — but the default is "no global Rust toolchain."
