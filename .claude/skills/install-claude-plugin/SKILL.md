---
name: install-claude-plugin
description: Install a Claude Code plugin declaratively in this repo. Use when asked to install, enable, or add a Claude Code plugin/marketplace by name (e.g. "install the plugins frontend-design and gopls-lsp").
---

# Installing Claude Code plugins declaratively

Reference: [Home Manager `programs.claude-code` options](https://nix-community.github.io/home-manager/options/home-manager/programs/claude-code.html) (covers `mcpServers`, `marketplaces`, `settings`, `rules`, `plugins`, and the rest of the module surface).

Claude Code's `settings.json` is managed by Home Manager as a read-only Nix store symlink, so the interactive plugin installer in the Claude Code UI fails with `EROFS: read-only file system`. Do **not** point the user at the interactive `/plugin` UI — it always fails with that error. Plugins must be installed declaratively instead.

The correct pattern (discovered from https://github.com/nix-community/home-manager/pull/8934#issuecomment-4172699593) is:

1. Confirm the plugin's directory name and marketplace. For plugins from `claude-plugins-official`, the directory name is the `plugins/<name>` folder in that repo (e.g. `plugins/frontend-design`); if unsure, check the repo or ask the user.
2. If the marketplace isn't already a flake input, add it in `flake.nix` (with `flake = false` since it's not a Nix flake):
```nix
claude-plugins-official = {
  url = "github:anthropics/claude-plugins-official";
  flake = false;
};
```
3. In `modules/home/cli/claude/plugins.nix`, reference the marketplace via `marketplaces`, then add the plugin ID to `claude.plugins.alwaysOn` (on everywhere) or to a group in `claude.plugins.groups` (on only where the host lists the group in `claude.plugins.enabledGroups`). **Do not name the `marketplaces` key `claude-plugins-official`** (or any other name Anthropic reserves for its own marketplaces): Claude Code's `/plugin` command only trusts those reserved names when the registered source is a live GitHub reference under the `anthropics` org, but Home Manager always registers marketplaces as a local `directory` source pointing at the fetched `/nix/store` path, discarding the GitHub provenance. A reserved name here always fails with an "untrusted source" error. Use a non-reserved key instead:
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
4. The `"plugin-name@marketplace-name"` syntax is how Claude Code resolves which plugin to load from which marketplace. The `inputs` variable is already available in all home modules because `flake.nix` passes it via `home-manager.extraSpecialArgs = { inherit inputs; }`.
5. Run `just deploy` to build and activate.

To update a marketplace to its latest commit, run `just update` — no manual hash management needed.
