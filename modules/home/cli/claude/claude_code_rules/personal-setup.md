# The user's machines and editor

This applies in every session, whatever the working directory.

- The user environment on every machine is declared with Nix in
  `~/nixos-config` (flake: two NixOS hosts, `desktop` and `thinkpad`, plus
  `ubuntu-gocloud`, an Ubuntu laptop where only Home Manager runs). Run
  `hostname` if the host matters.
- Don't install tools imperatively (`apt`, `npm -g`, `pip install --user`,
  `cargo install`, `nix profile install`, curl-pipe installers). For a one-off
  command use `nix run nixpkgs#<pkg>` or `nix shell nixpkgs#<pkg>`; for
  something permanent, propose adding it to the right module in
  `~/nixos-config`. Project toolchains come from `devenv` + `direnv`.
- Most dotfiles under `~` are Home Manager symlinks into `/nix/store`. Editing
  them in place fails or gets overwritten on the next switch: change the
  module in `~/nixos-config` instead.
- Claude Code itself is configured from
  `~/nixos-config/modules/home/cli/claude/` (one file per concern, options
  under `claude.*`): settings, plugins and plugin
  groups, marketplaces, MCP servers, the global rules (this file) and skills.
  `settings.json` is writable but declared keys win on the next switch, so a
  lasting change goes in those modules.
- Auto-memory (`projects/*/memory` in each account's config dir) stays on one
  machine and one account, unless cloud memory has moved it to the Claude
  account. A lesson
  or preference that matters everywhere goes in a global rule or skill under
  `modules/home/cli/claude/`, or in the relevant repo's `CLAUDE.md`; keep memory for facts
  about one machine or project, and name the host in machine facts.
- The editor is `kvim` (`$EDITOR`), a Neovim built by the `krappvim` flake in
  `~/dev/krappvim` and consumed by `~/nixos-config` as a flake input.
- Before changing either repo, or to answer questions about how they work,
  invoke the `personal-setup` skill, then read that repo's `CLAUDE.md`.
