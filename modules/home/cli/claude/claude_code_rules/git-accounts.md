# Git and GitHub accounts

The user has a personal identity and a work identity on the same machines.
The rule that picks one: **repos owned by `KrappRamiro` or by the
`club-vanta` organization on GitHub are personal; everything else is
work.** The user created and administers `club-vanta`. Today the personal
repos are `nixos-config`, `krappvim`, `web-starter` and the `club-vanta`
repos (`club-vanta-com`, `velvet`, `alter-tracker-backend`).

## How it is wired

"The work machine" is the Ubuntu laptop `ubuntu-gocloud`. The NixOS hosts
(`thinkpad`, `desktop`) are personal-only: steps for the work machine cannot
be done from them.

Don't work around this setup (no editing remotes, no `gh auth switch`, no
`git config user.email` overrides). Use plain `github.com` URLs and let it
route.

- **Commit email:** `~/.config/git/local.config` (untracked, only on the
  work machine, `ubuntu-gocloud`) sets the work email. A Home Manager `includeIf
  hasconfig:remote.*.url` on `KrappRamiro/` or `club-vanta/` switches
  it to `contact@krapp.dev`. Machines without `local.config` are personal-only.
- **SSH (git):** on the work machine, `~/.ssh/config` (untracked) makes
  `github.com` use the work key and adds a `github-personal` alias with the
  personal key. `local.config` rewrites `git@github.com:KrappRamiro/` to
  `git@github-personal:KrappRamiro/`, and needs the same rewrite for
  `club-vanta/`:
  `[url "git@github-personal:club-vanta/"] insteadOf = git@github.com:club-vanta/`.
- **gh CLI:** the `gh` on PATH is a wrapper (`modules/home/cli/gh.nix` in
  nixos-config). If the command targets a `KrappRamiro/` or `club-vanta/`
  repo (a `-R` / positional argument, or the current repo's `origin`), it
  runs with the `KrappRamiro` token via `GH_TOKEN`. Otherwise it uses the active account,
  which on the work machine is the work account. It also serves as git's
  HTTPS credential helper.
- **glab:** one account per host, no wrapper.

Diagnosing "Repository not found" or "Permission denied (publickey)":
`git remote get-url origin`, `ssh -T git@github.com`,
`ssh -T git@github-personal`, `gh auth status`. GitHub answers "not found"
when the account in use has no access to a private repo.

## Confidentiality (hard rule)

Personal repos must never contain work identifiers: no work email, no
client names, no client repo names or paths, in files, commit messages,
branch names, or commit metadata. `nixos-config` is meant to become public,
and its history was already rewritten once to remove these.

- Work-specific config goes in untracked machine-local files:
  `~/.config/git/local.config`, `~/.ssh/config`,
  `~/.claude/rules/*-local.md`.
- Before committing in a personal repo, check `git config user.email` and
  grep the staged diff and the message for the identifiers listed in the
  machine-local rule (if one exists). If any appear, stop and ask.
