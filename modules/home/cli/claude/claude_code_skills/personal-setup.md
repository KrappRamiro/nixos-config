---
name: personal-setup
description: Use before changing ~/nixos-config or ~/dev/krappvim, before installing or configuring any tool, dotfile, desktop app or Claude Code setting on the user's machines, or when asked how the user's Nix config, Home Manager, Claude Code setup or Neovim (kvim) config works. Explains how both repos are laid out, how changes are built, checked and deployed, and the traps to avoid.
---

# The user's Nix config and Neovim config

Two personal repos, both owned by `KrappRamiro` on GitHub (personal
identity, see the `git-accounts` rule). Each repo's `CLAUDE.md` is the
authoritative, more detailed source: read it before editing. This skill is
the map for sessions that start somewhere else.

The user is still learning Nix and Neovim. Do the work yourself, then
explain what changed and why in plain language.

## ~/nixos-config

### Hosts

| Host | Kind | Apply with |
|------|------|-----------|
| `desktop` | NixOS (AMD GPU) | `just deploy` |
| `thinkpad` | NixOS (TLP, fingerprint, steam) | `just deploy` |
| `ubuntu-gocloud` | Ubuntu, Home Manager standalone (`homeConfigurations.krapp`) | `just home-switch` |

`just deploy` reads the NixOS host from `.machine-name` (gitignored, one
per machine) and refuses to run on a non-NixOS machine. `just home-switch`
ignores it. Use `hostname` to know where you are. On `ubuntu-gocloud`,
system packages, kernel, GRUB, GDM and `/etc` belong to Ubuntu; this repo
only manages the user environment, and GUI apps need `config.lib.nixGL.wrap`
to get OpenGL.

### Layout

- `flake.nix`: inputs and outputs. `mkHost` builds NixOS hosts, `mkHome`
  builds the standalone Home Manager config. Every input with its own
  nixpkgs follows the root `nixpkgs` (`nixos-unstable`).
- `hosts/<host>/configuration.nix`: NixOS system entrypoint (not on
  `ubuntu-gocloud`).
- `hosts/<host>/home.nix`: Home Manager entrypoint. Toggles modules with
  options such as `sway.enable = true;` and holds host-only settings
  (monitors, workspaces, nixGL wrappers).
- `modules/core/`: NixOS system modules shared by NixOS hosts.
- `modules/nix/`: system-level programs.
- `modules/home/`: Home Manager modules. `default.nix` imports all of them
  unconditionally; each defines an `enable` option the hosts turn on.
  `base.nix` holds settings shared by every host. `cli/` and `gui/` split
  terminal tools from desktop apps.
- `pkgs/`, `overlays/`: local packages and overrides.

### Conventions

- Adding a tool: put it in the module that fits (or a new module under
  `modules/home/cli|gui/`, imported in `modules/home/default.nix`, with an
  `enable` option turned on in the hosts that want it). Search packages and
  options with the `nixos` MCP server, not from memory.
- Colors come from Stylix through `config.theme.palette`
  (`modules/home/gui/theme.nix`). Never hardcode hex colors in a module; add
  a named color to the palette.
- No global Rust (or other language) toolchain: projects use
  `devenv` + `direnv`.
- Unfree packages are already allowed; no `--impure`.
- Desktop is sway + waybar + swaync + rofi + ghostty, themed by Stylix.
- New files must be known to git (`git add -N <file>`) or flake evaluation
  ignores them.

### Checks and deploy

- `just check`: evaluates all three hosts, runs deadnix, statix and the
  formatter check. Run it before every commit. `just fmt` formats.
- Apply changes yourself to test them, without asking first: `just
  home-switch` (no sudo) or `just deploy` (`sudo nixos-rebuild` is
  passwordless on both NixOS hosts; other sudo commands prompt, so ask the
  user to run those with `! <command>`). Say in the report what you
  applied.
- `just update` updates all flake inputs (and the claude-mem hash).
- `just update-claude` updates only Claude Code: it comes from a separate
  `claude-code-nix` input (`sadjow/claude-code-nix`, Anthropic's native
  binary, updated within hours instead of waiting on Hydra), and the recipe then runs `just deploy` on NixOS or
  `just home-switch` elsewhere. A daily user timer (`claude-update`,
  `claude.autoUpdate.enable`) runs it on every host and leaves `flake.lock`
  modified to commit; it skips when the repo has other uncommitted changes.

## Claude Code setup

Everything lives in `modules/home/cli/claude/`, through Home Manager's
`programs.claude-code`. `default.nix` holds the package and shared settings
and imports one file per concern, each with its own options under `claude.*`:
`plugins.nix`, `mcp.nix`, `instructions.nix` (rules and skills),
`accounts.nix`, `claude-mem.nix`, `auto-update.nix`. Hosts only set options;
to change a default for one host, set the option there, not in the module.

- `mutableSettings = true`: activation merges declared keys into a writable
  `~/.claude/settings.json`. Declared keys win; keys Claude Code adds at
  runtime are kept; removing a declaration does not remove the key. Make
  lasting changes in the module, not in the file.
- Plugins: `claude.plugins.alwaysOn` is on everywhere. Domain plugins sit
  in `claude.plugins.groups`; a host enables groups with
  `claude.plugins.enabledGroups` (default `[ "infra" ]`). Both lists are set
  in `config`, so a host adds to them. Groups
  left off are written as `false`, and the generated
  `disabled-plugin-groups` rule tells Claude they exist. A project can turn
  one on in its own `.claude/settings.json`.
- Marketplaces are flake inputs (`flake = false`) registered as local
  directories. Never name one with a name Anthropic reserves (such as
  `claude-plugins-official`): use a `-nix` suffix. The local marketplace
  `krapp-plugins-nix` lives in `modules/home/cli/claude/claude_marketplace`.
  To add a plugin, use the repo's `install-claude-plugin` skill.
- MCP servers live in `mcp.nix`, each behind `claude.mcp.<name>.enable`
  (nixos, context7, playwright and chrome-devtools pointed at
  `claude.mcp.browser.package`, redmine, aws, notion, espressif,
  onepagelove: on by default; `claude.mcp.cloudflare.enable` off by default;
  `claude.mcp.oci.enable` follows `oci.enable`).
- Global rules: `modules/home/cli/claude/claude_code_rules/*.md`, listed in
  `instructions.nix`. They load in full in every session, so keep them short.
- Global skills: `modules/home/cli/claude/claude_code_skills/*.md`, listed in
  `instructions.nix`. A host drops a default one with `claude.excludeRules` or
  `claude.excludeSkills`. Only the description is in context until invoked, so put
  situational guidance here, not in rules. Host-specific ones are added
  with `lib.optionalAttrs` behind an option, one per skill: on the work
  laptop only, the `eset-antivirus-diagnosis` skill
  (`claude.esetAntivirus.enable`).
- Local LLMs: `modules/nix/local-llm.nix` (NixOS, desktop) serves
  self-hosted models with llama-swap + llama.cpp on port 8091, LAN only.
  `modules/home/cli/local-llm.nix` adds `claude-local` (Claude Code
  against them, own config dir `~/.claude-local`), `claude-local-task`
  (one task in a throwaway worktree, returns a patch) and `ask-local` (one
  prompt in, one answer out, for small text chores), and declares the
  `delegate-local` rule and skill itself, next to those commands
  (`localLlm.delegateRule.enable`, off on `ubuntu-gocloud`).
- Machine-local, untracked rules go in `~/.claude/rules/*-local.md` (work
  identifiers must never enter this repo).
- Two accounts on `ubuntu-gocloud` (the NixOS hosts turn
  `claude.workAccount.enable` off): `claude-personal` (plain `~/.claude`; opens
  links in `claude.personalAccount.browser`, the snap Firefox here) and `claude-work`
  (`CLAUDE_CONFIG_DIR=~/.claude-work`, `claude.workAccount.*`, whose entries
  symlink back into `~/.claude`, so settings, plugins, rules and skills are
  shared). Transcripts and auto memory are per account, so `/resume` only
  lists the current account's sessions.
- `~/.claude/projects` is a symlink to `~/.local/share/claude-projects`
  (`claude.projectsDir`) on `ubuntu-gocloud`; the work account uses
  `~/.claude-work/projects`, a real folder.
  On `desktop` and `thinkpad` the option is `null` and `~/.claude/projects` is a
  real folder, so cloud memory can move memories to the Claude account (it
  refuses folders behind a symlink).
- claude-mem's npm dependencies are a fixed-output derivation; its hash
  refreshes through `just claude-mem-hash` (run by deploy, home-switch and
  update). Commit the hash file with the lock change.

After changing the Claude module, a rule or a skill: `just check`, then
`just home-switch` or `just deploy`. Changes take effect in the next
Claude Code session.

## ~/dev/krappvim

Neovim config packaged with Nix (nix-wrapper-modules) and lazy-loaded with
lze. The binary is `kvim`, also `$EDITOR`.

- `module.nix`: the wrapper module. Every plugin and every external binary
  (LSP servers, formatters, linters) is declared here.
- `init.lua`: options, lze handlers, list of spec imports.
- `lua/keymaps.lua`: global keymaps. `lua/lze_specs/<plugin>.lua`: one spec
  per plugin.
- Adding a plugin: `module.nix` + `lua/lze_specs/<name>.lua` + import in
  `init.lua` + a row in `README.md`. Every plugin is lazy-loaded.
- LSP: follow the header of `lua/lze_specs/lsp.lua`, binary in
  `runtimePkgs`. Rust uses rustaceanvim, never a `rust_analyzer` spec.
- Comments are in Spanish and explain the why.
- Check: `nix flake check --print-build-logs` (stylua, selene, nixfmt,
  statix, deadnix, headless smoke test). A passing build does not prove
  behavior: test it in the built editor.
- Pinned plugin sources: `result/kvim-packdir/pack/myNeovimPackages/`.
- The startup dashboard is chosen from Nix with `settings.dashboard`
  (presets and pieces, in `nix/dashboard/`). Guide with every option:
  `docs/dashboard/README.md`.

### Release into the system

1. Commit and push in `~/dev/krappvim`.
2. In `~/nixos-config`: `nix flake update krappvim`, `just check`, commit
   and push `flake.lock`.
3. Apply with `just deploy` or `just home-switch` and test the new `kvim`.

`kvim` is installed system-wide on NixOS hosts (`flake.nix`) and through
`home.packages` on `ubuntu-gocloud`.
