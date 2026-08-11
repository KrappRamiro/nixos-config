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

## Known environment quirks — `ubuntu-gocloud` only

These are facts about the physical machine, not about this repo's Nix code. They don't apply to `desktop` or `thinkpad`. Check `.machine-name` (or `hostname`) before assuming any of this is relevant.

### ESET Endpoint Antivirus is installed and can interfere with almost anything that touches the filesystem or the network

`ubuntu-gocloud` runs **ESET Endpoint Antivirus** (`eea.service`) with real-time (on-access) protection, centrally managed via ESET PROTECT (`eraagent.service` / `ERAAgent`). Treat it as a standing suspect for *any* unexplained failure on this host, not just Nix builds — anything that involves writing a file that resembles malformed/fuzzing/exploit test data, or downloading over HTTPS, can be affected:

- **On-access file scanning**: it can silently quarantine a file the instant it's written to disk (even mid-build, inside a sandbox), turning what looks like a filesystem/permissions bug into `PermissionDenied` / `Operation not permitted` on a file that was just fine seconds before, or that vanishes between two commands.
- **Full TLS interception**: it MITMs HTTPS traffic on this machine to scan it in transit. `curl -v` against any HTTPS URL will show a certificate chain re-signed by `issuer: CN=ESET SSL Filter CA`, not the site's real CA. If ESET doesn't like what's streaming in, it resets the connection (`Recv failure: Connection reset by peer`) before the file ever reaches disk. This means a download can fail for antivirus reasons even before the on-access scanner gets a chance to act.

**Generic symptom pattern that should make you suspect ESET**, regardless of which tool or package triggers it:
- A `PermissionDenied`/`Operation not permitted` error on a freshly-created or freshly-downloaded file, especially one with no plausible reason to have restrictive permissions.
- A file that exists when you `ls`/`stat` it once, then is gone or unreadable moments later, with no `rm`/build step of your own that would explain it.
- An HTTPS download that resets mid-transfer for no networking-related reason.
- Any of the above happening on a file whose name/content looks like a security test fixture (fuzzing corpora, deliberately malformed images/archives/binaries, exploit PoCs, EICAR-like strings) — these are exactly what a heuristic AV engine is tuned to flag, and upstream projects often ship them unmodified in their source/test trees.

**Don't spend time re-diagnosing the build tool, the package manager, or disk/store corruption first** when you see this pattern — check ESET before anything else. It's much faster and it's usually the actual cause.

### How to interact with ESET from a Claude Code session

All the CLI tools live under `/opt/eset/eea/bin/` and `/opt/eset/eea/sbin/`. Every one of them supports `--help`. **Some subcommands work as the regular user (`krapp`), most require `sudo`** — and `sudo` on this machine needs an interactive password, which the Bash tool cannot supply (no TTY). When a command needs sudo, **don't try it yourself, don't loop on `sudo -n`, and don't guess the password** — ask the user to run it themselves via `! <command>` and read the output back from their message, exactly like you'd hand off any other privileged/interactive step.

**Works without sudo — always try these first:**

| Command | What it shows |
|---|---|
| `/opt/eset/eea/bin/quar -l` | Quarantine listing: id, timestamp, full original path, detection name, detection type (e.g. `Trojan`), file size, hash (SHA-1). **This is the single best first move for any ESET-suspected issue** — if the file/path involved in your error shows up here, causation is confirmed immediately, no further digging needed. |
| `/opt/eset/eea/bin/odscan -l` | Currently running on-demand scans (usually empty) |
| `/opt/eset/eea/bin/odscan --list-profiles` | Available scan profiles (`@In-depth scan`, `@Smart scan`, ...) |
| `/opt/eset/eea/sbin/lslog -s` | On-demand scan history log |

**Needs `sudo` — ask the user to run and paste back the output:**

| Command | What it shows |
|---|---|
| `sudo /opt/eset/eea/sbin/lslog -d` | Detection Log (actual threat detections — the one that matters most after `quar -l`) |
| `sudo /opt/eset/eea/sbin/lslog -b` | Blocked-files log |
| `sudo /opt/eset/eea/sbin/lslog -u` | URL log (relevant for the TLS-interception/web-filter failure mode) |
| `sudo /opt/eset/eea/sbin/lslog -t` | Network Access Protection log |
| `sudo /opt/eset/eea/sbin/lslog -e` | General event log (module updates, scheduled scans — least likely to be useful, but it's the default view, so it's easy to hit by accident) |
| `sudo /opt/eset/eea/sbin/lslog -l` | Device control log |
| `sudo /opt/eset/eea/bin/lsdev -l` | Connected/recognized devices |
| `sudo /opt/eset/eea/bin/upd -l` | Installed detection-engine module versions |
| `sudo /opt/eset/eea/sbin/lic -s` | License/activation status |

Add `-f`/`--follow` to any `lslog` view to tail it live; `-c`/`--csv` for machine-parseable output. `lslog` with no type flag defaults to the event log, not detections — pick the flag deliberately, don't rely on the default.

**Mutating commands — never run these yourself, and don't suggest running them without the user's explicit go-ahead**, since they change what ESET will flag or restore a quarantined file to disk:

| Command | Effect |
|---|---|
| `sudo /opt/eset/eea/bin/quar -e <id>` | Restore a quarantined file **and** auto-create a Detection exclusion for it (by hash) — the normal one-shot fix once a false positive is confirmed |
| `sudo /opt/eset/eea/bin/quar -r <id> [--restore-path=path]` | Restore only, no exclusion (will likely get re-quarantined on next access) |
| `sudo /opt/eset/eea/bin/quar -d <id>` | Permanently delete a quarantined file |
| `sudo /opt/eset/eea/bin/upd -r <hours>` | Roll back the detection engine and block updates for N hours |

### Diagnostic workflow for a new ESET-suspected issue

1. Reproduce the failure with the most minimal command possible (isolate it from `home-manager`/`just deploy` if you can — e.g. build just the one failing derivation with `nix build`, or `curl -v` the one URL, so you have a clean, small repro before looping the user in).
2. Run `quar -l` (no sudo). If the path/filename from the error is listed, you're done diagnosing — move to the fix.
3. If `quar -l` doesn't show it, it might be a network-layer block instead of a file-quarantine: re-run the download with `curl -v` and check whether the TLS issuer is `ESET SSL Filter CA` and whether the connection resets.
4. If neither shows anything, ask the user to pull the sudo-gated logs (`lslog -d`, `-b`, `-u`) around the failure's timestamp before concluding it's *not* ESET — those logs see more than quarantine does.
5. Fix is (almost always) a **Detection exclusion by SHA-1 hash**, not a path-based Performance exclusion — Performance exclusions don't support wildcards in the middle of a path, so they can't match a file that lands in a different `/nix/store/<hash>-...` subpath every time a package's pinned source hash changes. Get the hash either from `quar -l`'s `Hash` column, or by fetching the file's known-good upstream content out-of-band (e.g. via the project's GitHub API, `repos/<owner>/<repo>/contents/<path>?ref=<tag>`, decoding the base64 `content` field and hashing it in memory) if the file itself won't survive being written to disk long enough to hash directly.
6. Because this host is managed via ESET PROTECT, a fix applied locally (`quar -e`, or the local ESET GUI) may not survive the next policy sync. If the user wants a durable fix, tell them the exclusion needs to be added at the ESET PROTECT policy level too, not just locally — that's on whoever administers ESET for this machine, not something fixable from the CLI alone.

**Known instance** (first one found, kept here as a worked example): `wuffs` (pulled in by `ghostty`) — ESET quarantines `test/data/artificial-jpeg/hippopotamus-bad-comment-length.jpeg` (a deliberately malformed JPEG in wuffs' own test corpus) as `Win32/Exploit.MS04-028`. Confirmed via `quar -l` on this machine and corroborated by an unrelated public report on the same file, [google/wuffs#164](https://github.com/google/wuffs/issues/164). This is a real, upstream-acknowledged false positive on a test fixture, not an actual threat.
