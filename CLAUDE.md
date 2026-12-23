# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Who does the work

Claude manages this config: make the edits, run the checks, verify the result. When a defect turns up along the way (a missing permission, a wrong default, a broken script), fix it in the same session instead of reporting it as the user's decision. The user is still learning Nix, so explain what changed and why in plain language, but do not hand the work back to them.

This is a personal repo (owned by `KrappRamiro`) that is meant to become public. The global `git-accounts` rule applies: no work email, client names or client paths in files, commit messages or branch names. Work-only config goes in untracked machine-local files.

## Commands

```bash
# Build and switch a NixOS host (desktop or thinkpad, read from .machine-name). Needs sudo.
just deploy

# Same, with --show-trace and --verbose
just debug

# Apply Home Manager standalone on ubuntu-gocloud (no sudo)
just home-switch

# Update all flake inputs (also refreshes the claude-mem hash)
just update

# Update only Claude Code (the claude-code-nix input), then deploy or home-switch depending on the host
just update-claude
```

```bash
# Evaluate all three hosts, run deadnix and statix, and check formatting (no build, no switch)
just check

# Format every Nix file (nixfmt, through the flake's `formatter` output)
just fmt

# Everything else (battery, disk cleanup, AppArmor for Nix Chromium on Ubuntu, ...)
just --list
```

Run `just check` before every commit. It only evaluates; to build without switching, use `nix build .#homeConfigurations.krapp.activationPackage` (Home Manager) or `nixos-rebuild build --flake .#<host>` (NixOS).

Apply changes yourself to test them: run `just home-switch` or `just deploy` after `just check` passes, without asking first, and say in the report what you applied. `sudo nixos-rebuild` needs no password on either NixOS host (the NOPASSWD rules in `modules/core/users.nix`), so run `just deploy` yourself. Other `sudo` commands still prompt; for those, ask the user to run `! <command>`.

The flake only sees files known to git: run `git add -N <file>` on new files before `just check` or a build, or they are silently ignored.

Unfree packages are allowed through `nixpkgs.config.allowUnfree` (in `modules/core/nix.nix` for NixOS, in `mkHome` in `flake.nix` for standalone Home Manager), so no `--impure` or `NIXPKGS_ALLOW_UNFREE` is needed.

## Architecture

NixOS flake config for two NixOS hosts, `desktop` and `thinkpad`, plus a Home-Manager-only host, `ubuntu-gocloud`. That one is a non-NixOS Ubuntu laptop: system packages, kernel, GRUB, GDM and `/etc` belong to Ubuntu, and this repo only manages the user environment through `homeConfigurations.krapp` in `flake.nix`. GUI apps there need `config.lib.nixGL.wrap` to get OpenGL. All three hosts are for user `krapp`.

`.machine-name` is a gitignored one-line file, one per machine. The `Justfile` reads it on every run, so it must exist. On NixOS hosts it holds the host name that `just deploy` builds; on `ubuntu-gocloud` it holds `ubuntu-gocloud` and only `just home-switch` applies (`just deploy` refuses to run on a non-NixOS machine). Use `hostname` to know which machine you are on.

**Flake inputs:** `nixpkgs` (tracking `nixos-unstable`), `home-manager`, the `krappvim` Neovim flake (`~/dev/krappvim`, see its own `CLAUDE.md`), `nur`, `stylix`, `nix-index-database`, `veila` (lock screen), `nixgl` (GL wrapper for the Ubuntu host), and several non-flake (`flake = false`) Claude Code plugin marketplaces. Every flake input that has its own `nixpkgs` follows the root one, so the lock file holds a single nixpkgs.

### Module hierarchy

```
hosts/
  desktop/
    configuration.nix   # System entrypoint: imports core, drivers, nix modules; host-specific settings only
    home.nix            # Home Manager entrypoint: enables/disables home modules via options
  thinkpad/
    configuration.nix   # ThinkPad-specific: TLP, fingerprint, mic LED udev, steam
    home.nix            # Same shape as desktop, with steam, kanshi and the battery modules enabled
  ubuntu-gocloud/
    home.nix            # No configuration.nix: non-NixOS host, Home Manager standalone only
    apparmor/           # AppArmor profile for Nix Chromium (installed by `just apparmor-nix-chromium`)

modules/
  core/               # NixOS system config shared by every NixOS host (audio, boot, fonts, networking, users, wayland...)
                      #   base.nix: system packages, Home Manager wiring, zsh, PAM limits
                      #   nix.nix:  nix settings, allowUnfree, weekly GC and store optimisation
  drivers/            # AMD GPU
  nix/                # System-level programs: pgadmin, typst, doctl, vlc, calibre-kindle, nix-du, local-llm (llama-swap + llama.cpp)
  home/               # Home Manager modules, all imported via home/default.nix
    base.nix          # Settings shared by all three hosts (username, EDITOR, default browser)
    cli/              # CLI tools (git, zsh, docker, k8s, aws-cli, claude, direnv...)
    gui/              # GUI apps (sway, waybar, ghostty, firefox, chromium, rofi, swaync...)

pkgs/                 # Local derivations (claude-mem node_modules and its hash file)
overlays/             # Package overrides (kiro-latest)
assets/               # Wallpapers, lock screen image, avatar
docs/superpowers/     # Specs and plans written with the superpowers skills
docs/local-llm/       # Local LLM notes: hardware, measured results, tuning, eval and benchmark scripts
.claude/skills/       # Project skill: install-claude-plugin
```

Knowledge about the work laptop itself lives in global skills, so every session on that machine has it whatever the working directory, and it survives a reinstall: Admin By Request (ABR), its privilege manager (`claude_code_skills/admin-by-request.md` plus a short rule, `claude_code_rules/admin-by-request.md`, behind `claude.adminByRequest.enable`), and ESET Endpoint Antivirus (`claude_code_skills/eset-antivirus-diagnosis.md`, behind `claude.esetAntivirus.enable`). Both options are set only on `ubuntu-gocloud`. Keep project skills in `.claude/skills/` for work on this repo only. The dpkg hook that keeps ABR's NSS module after `systemd` lives in `hosts/ubuntu-gocloud/abr/` and is installed by `just abr-nss-order`.

Modules are toggled in `hosts/<host>/home.nix` (e.g. `claude.enable = true`). All home modules are imported unconditionally in `modules/home/default.nix`; the enable flags control whether they activate. A new module needs an import there and an `enable` option.

Look up packages and options with the `nixos` MCP server instead of from memory: nixpkgs unstable moves fast.

`.github/workflows/release.yml` tags and releases every push to `main` (`vYYYY.MM.DD`, with a suffix for repeats). There is no CI check, so `just check` is the only gate.

### Claude Code setup

`modules/home/cli/claude/` configures Claude Code through Home Manager's `programs.claude-code`, one file per concern, each with its options under `claude.*`: `default.nix` (package, shared settings, imports the rest), `plugins.nix` (marketplaces, `claude.plugins.alwaysOn`, `claude.plugins.groups`, `claude.plugins.enabledGroups`), `mcp.nix` (one `claude.mcp.<name>.enable` per server), `instructions.nix` (global rules in `claude_code_rules/`, global skills in `claude_code_skills/`, `claude.excludeRules`/`excludeSkills`), `accounts.nix` (`claude.workAccount`), `claude-mem.nix` (`claude.mem`) and `auto-update.nix` (`claude.autoUpdate`). Hosts only set options; a new knob goes in the file it belongs to, with a default that keeps today's behavior. The `personal-setup` skill (`claude_code_skills/personal-setup.md`) and the `personal-setup` rule (`claude_code_rules/personal-setup.md`) tell sessions outside this repo how this repo and krappvim work. Update them in the same commit when you change any of these:

- a host (added, removed, renamed, or switched between NixOS and Home Manager standalone);
- a `just` recipe they name (`deploy`, `home-switch`, `check`, `update`, `fmt`) or how it behaves;
- the top-level layout (`hosts/`, `modules/*`, `pkgs/`, `overlays/`) or how modules are toggled;
- a repo-wide convention (palette colors, devenv instead of global toolchains, unfree, `git add -N`);
- how Claude Code is configured in `modules/home/cli/claude/`: its options, `mutableSettings`, plugin groups, marketplace naming, which MCP servers exist, where rules and skills live, the two accounts;
- how krappvim is built, checked, or released into this repo.

Changes inside one module (a new sway keybinding, a package added to a list) don't need it. Keep the rule short: it loads in every session.

Rules load in full in every session, so keep them short; situational guidance goes in skills. To add a plugin, use the `install-claude-plugin` skill. Changes take effect after a switch, in the next Claude Code session.

The local Claude marketplace lives at `modules/home/cli/claude/claude_marketplace` and holds the `interactive-book` plugin, with tests run by `python3 -m unittest discover -s modules/home/cli/claude/claude_marketplace/plugins/interactive-book/tests`.

### Local LLMs

Before changing a local model, a llama-server flag or a chat template (`modules/nix/local-llm.nix`, the `local-llm.models` list in `hosts/desktop/configuration.nix`, `hosts/desktop/*-chat-template.jinja`, `modules/home/cli/local-llm.nix`), or before testing or comparing models, read `docs/local-llm/README.md`. It holds the desktop's hardware, what limits speed, every setting already measured, the template bugs, how to run the evaluation and benchmark scripts, what to monitor, and the pending tests. Add new measurements and lessons there.

### Colors

Stylix (`modules/home/gui/theme.nix`) holds the color scheme. Its automatic styling is off; modules that write their own CSS or config (sway, waybar, swaync, osd, rofi) read named colors from `config.theme.palette` (for example `p.yellow`, `p.border`). Do not hardcode hex colors in modules: add a name to the palette instead.

### Rust development

There are no system-wide or home-wide Rust modules. All Rust development is done per-project via `devenv` + `direnv`. If you ever need a global `rustup` for `cargo install <tool>`, add it back to `modules/home/cli/useful.nix`, but the default is "no global Rust toolchain."

## Verifying changes

A passing `just check` proves the config evaluates, not that it works. After a switch, check the result on the real system: the generated file under `~` (it is a symlink into `/nix/store`), `systemctl --user status <unit>` for services, `swaymsg reload` for sway config. Say in the report what you checked.

## Traps and practices

Learned the hard way. Every session adds to this list (see the global `repo-traps` rule).

- `just deploy` and `just home-switch` build the working tree, so they also apply uncommitted changes left by other sessions. Run `git status` first, and ask before applying changes that are not yours.
- Waybar `on-click` fires on button press. For an action that locks, suspends or hibernates, use `on-click-release`: otherwise the lock surface (Veila also locks before sleep) takes the release away from waybar, GTK keeps the pointer grab on that button, and every later click on the bar runs the action again. `systemctl --user restart waybar` clears a stuck grab.
- `veila preview --preview-png=<path>` renders sample data (a fixed song, not the real MPRIS player), so it cannot verify now playing changes. Use `veila check-config` plus `playerctl -l` / `playerctl -p <player> metadata`, or a real `veila lock`.
- The RX 9070 serves the local models; since December 12, 2026 the monitor is on the iGPU, so a VRAM overflow no longer takes the screen down, but with the ROCm backend a model that fills its VRAM does not spill to RAM: llama-server crashes. Keep at least 1.5 GB of VRAM free at peak, measured with `docs/local-llm/eval/ctx-test.sh` (25k-token prompt), before deploying a new model or placement. llama-server's `-ot` disables `--fit`, so with `-ot` the placement (`--n-cpu-moe`) is manual. On ROCm, weights mapped from the file (`--load-mode mmap`) make long agent runs stall forever (amdgpu SVM keeps re-reading evicted pages); the module sets `--load-mode none` for ROCm, which holds the weights in RAM (about 21 GB with the prompt cache full) and leaves no room for an agent command that evaluates this flake: keep the desktop's zram swap, and a one-minute `bench.sh` does not show it: test backend or load-mode changes with a real 40-minute agent run. Details in `docs/local-llm/README.md`.
- Local LLM measurements: run tests under `docs/local-llm/eval/monitor.py`, which keeps results in `~/.local/share/local-llm-eval/results` (not `~/.cache`) and never overwrites a run. Three readings lie on this desktop: system iowait and `/proc/pressure/io` (Ghostty's io_uring waits count as io, about 80% with no disk reads; use the llama-server cgroup's pressure and NVMe sector counts), a single read of `gpu_busy_percent` (instantaneous, jumps 0 to 94 within a second; average several), and `ps -o %cpu` (lifetime average; use `/proc/PID/stat` deltas). ROCm VRAM is invisible in `amdgpu_gem_info`; `sudo llm-diag vram` reads it from fdinfo. Find the RX 9070 by PCI ID `0x7550`, not by card number.
- Scripts built with `writeShellApplication` run with `errexit`, `nounset` and `pipefail`. A command that may fail inside `$(...)`, such as `git` outside a repo, needs `|| true`: otherwise the Claude Code statusline script exited with 128 and printed nothing in any folder that is not a git repo.
- Running `claude-local`, `claude-local-task` or the eval scripts from inside a Claude Code session inherits its `CLAUDE*` variables: `CLAUDE_EFFORT` changes the effort sent, `CLAUDE_CODE_CHILD_SESSION` turns transcripts off. Strip them (`env -u ...`, as `overnight.sh` does) for any measurement. `claude-local -p` in a folder that `~/.claude-local/.claude.json` does not trust (every `claude-local-task` copy) skips the global rules that an interactive session loads; trust covers only the exact path. See the README, "Context used by claude-local".
- An eval pass rate is not a result until the failures behind it have a cause. Read a sample of failed runs (`stream.jsonl`, patch, grader detail) before comparing arms: twice in the 20261212 night the main cause was the grader, not the model, and the user had to ask why runs failed.
- A second `--settings` on `claude-local` (as the eval arms' `-x --settings '{"outputStyle":...}'`) replaces its own settings file instead of merging: the run starts in `default` permission mode without the allow list, and `-p` refuses most Bash. The 20261212 night ran S1 `none`/`rules` and every arm from S2 on like that. Check `permissionMode` in the `init` event of `stream.jsonl` (`docs/local-llm/eval/failure-signals.py` counts the refusals).
- Never edit a bash script while it runs: bash reads it as it goes, and a running `suite.sh` died with a syntax error after an edit. `overnight.sh` runs from a copy of itself for this reason; `suite.sh`, `grade.sh` and the step files are read fresh per run or step, so edit them only between runs, or write a copy and `mv` it over the original (a rename is atomic; a running bash keeps the old file).
- Calibrate a `facts` grader with correct answers in every language and format the model may use: the agent answers in English unless the project's output style asks for Spanish, and wraps key words in `**bold**` or backticks. A Spanish-only regex failed 8 correct runs of `lector-next` overnight and biased the context comparison; regrade stored runs after a fix instead of rerunning them.
- Auto mode refuses `sudo llm-diag rm-model` and edits to `~/.claude-local/.claude.json` even when a handoff authorizes them: hand the user the exact `! command` for deletions, and test trust or settings in a scratch `CLAUDE_LOCAL_CONFIG_DIR` instead of the real config.
- In a module of the standalone Home Manager config, `"${somePath}"` for a file inside this repo can point into the store copy of the whole repository, so any edit anywhere changes the generation (it failed correct `drv` eval runs). Copy just the file with `builtins.path { path = p; name = baseNameOf p; }`, as `modules/home/gui/veila.nix` does. Check with an unrelated edit: `homeConfigurations.krapp.activationPackage.drvPath` must not change.
- Stopping `llm-overnight` (or a Harbor `night.sh` ending) starts `claude-update.timer` again, and an overdue run fires at once: it updates `flake.lock` and switches the working tree, uncommitted edits included, within minutes. Commit or finish edits before stopping a night, and commit the lock it leaves. The daily run also leaves `flake.lock` modified at random times, and the same bump may already be on origin: a plain `git pull` then refuses or conflicts. `pull.rebase` and `rebase.autoStash` in `git.nix` cover the dirty tree; if the lock conflicts, take origin's and rerun `just update-claude`.
- Docker on the desktop is rootless: a container cannot reach the host's `127.0.0.1`, and auto mode refuses a listener on `0.0.0.0` (it would expose the model to the LAN). Pass host services through a Unix socket in a bind-mounted folder, as `docs/local-llm/eval/harbor/bridge.sh` does. Harbor's Claude Code agent defaults to `bypassPermissions` and has no `--tools`: use `harbor/run.sh`, and check `permissionMode` in the `init` event.
- `programs.git.settings` keys become raw git config sections, and a misspelled one evaluates fine but git ignores it: aliases go under `alias` (singular); `aliases` silently did nothing. Check with `git config --get-regexp '^alias\.'` after a switch.
- Don't copy a config value (battery thresholds, paths, sizes) into scripts, `just` recipes or menu labels: define it once and have the rest read it. The user had to ask for this when the TLP thresholds were repeated in three files. For TLP, `tlp setcharge` without numbers reapplies the configured thresholds and `/etc/tlp.conf` holds them for display.
- Overskride's "An Error Occurred: this usually happens when the bluetooth service is disabled" means any error at startup, not a stopped service. The usual cause is the adapter name it saved in dconf (`dconf dump /io/github/kaii_lb/`) no longer existing: after resume the ThinkPad adapter came back as `hci1`, and restarting bluetooth does not change the index. The launcher in `modules/home/gui/waybar.nix` clears a stale name; reproduce with `GSETTINGS_BACKEND=memory` (default settings) in a headless sway.
- The Veila patch (`pkgs/veila-remote-artwork.patch`) is built against whatever Veila rev `flake.lock` holds, and the daily `claude-update` run bumps it: a hunk that no longer applies fails the whole deploy with "Hunk #1 FAILED" in `veila-*.drv`. Rebase or drop the hunk against the new source (`nix flake prefetch github:naurissteins/Veila/<rev>`, then `patch --dry-run` on a copy), and build `homeConfigurations.krapp.config.programs.veila.package` to prove it.
- `calibre-kindle` overrides `unrarSupport`, so calibre builds locally and nixpkgs' own test suite runs: a failing upstream test (9.17 `test_clone`) blocks the whole deploy. The module sets `doCheck = false` for that; drop it once nixpkgs fixes the test. After a deploy that exits 4, check `journalctl -u nixos-rebuild-switch-to-configuration`: the rootless `docker.service` user unit can hit `start-limit-hit` on restart, and `systemctl --user reset-failed docker.service` then `start` clears it.
- To prove a refactor changes nothing, save the three hosts' `home.activationPackage.drvPath` (and `toplevel.drvPath`) before, compare after, and run `nix run nixpkgs#nix-diff -- <old>.drv <new>.drv` on any that differ. Splitting a module across files reorders `home.packages`, so `home-manager-path` (and the fontconfig file built from it) differs even when the package set is the same; compare the sorted store paths instead. Moving a file referenced as `./x` keeps its store path only if the basename stays the same.
- Flatpak on `ubuntu-gocloud` comes from nixpkgs (`hosts/ubuntu-gocloud/home.nix`), and its sandbox works because of the `nix-bwrap` AppArmor profile. Home Manager doesn't link a package's systemd user units, so `org.freedesktop.Flatpak` failed with "Unit flatpak-session-helper.service not found" until the units were linked through `xdg.configFile`. New D-Bus service files need `systemctl --user daemon-reload` plus a bus `ReloadConfig` (or a new login). The `cp: cannot stat '/run/current-system/...index.theme'` that `flatpak install` prints comes from a NixOS-only path in the icon-cache trigger: it is harmless here. Test permissions headless with `flatpak run --command=sh <app> <script>`. Sway runs under nixGL, so its Mesa variables (`GBM_BACKENDS_PATH`, `LIBGL_DRIVERS_PATH`, ...) leak into every sandbox and the app loses the GPU ("MESA-LOADER: failed to open dri"): the declared global override unsets them. Home Manager owns `mimeapps.list`, so a Flatpak app's URL schemes (Notion's `notion://` login) must be declared in `xdg.mimeApps`. Launchers and browsers see new exports only after a new login.
- On `ubuntu-gocloud`, apps that Ubuntu also ships (snap Firefox) show up twice in rofi. To relabel or hide the system one, declare `xdg.desktopEntries.<same ID>` (snap IDs look like `firefox_firefox`). Home Manager puts it in `~/.nix-profile/share/applications`, not `~/.local/share/applications`, and it wins only because `~/.nix-profile/share` comes before `/var/lib/snapd/desktop` in sway's `XDG_DATA_DIRS` (check `/proc/<sway pid>/environ`). statix rejects repeated `xdg.dataFile."..."` keys: keep them in one `dataFile = { ... }` set.
- Steam from nixpkgs can't run on `ubuntu-gocloud`: its client and many games need 32-bit OpenGL/Vulkan, and both nixGL and `targets.genericLinux.gpu` provide only 64-bit Mesa. `steam.flatpak.enable` installs Flathub's Steam instead (its own 32/64-bit GL runtimes; the global Flatpak override already unsets the nixGL Mesa variables). Controller udev rules (`steam-devices`) would need root and are not installed. If the client stops at "Unexpected Transport Error (0x3008)", ESET's web proxy is in the way (see the `eset-antivirus-diagnosis` skill). XWayland windows (Steam, X11 games) look blurry on the 1.2-scaled monitor: sway 1.12 upscales them and has no setting against it.
- A Claude Code bump merged into nixpkgs `master` reaches you only after Hydra advances `nixos-unstable`, which stalled for a week in December 2026 (the lock already held the channel head, so `just update-claude` changed nothing). Claude Code now comes from `sadjow/claude-code-nix` (`claude-code-nix` input). To check whether a nixpkgs merge has landed in a channel: `gh api repos/NixOS/nixpkgs/compare/<merge sha>...nixos-unstable --jq .status` (`behind` means not yet).
