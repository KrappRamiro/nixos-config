---
name: eset-antivirus-diagnosis
description: Diagnose ESET Endpoint Antivirus interference on the ubuntu-gocloud host — silent file quarantine, PermissionDenied/Operation not permitted on freshly-written files, files vanishing between commands, or HTTPS downloads resetting mid-transfer. Only relevant on ubuntu-gocloud (check .machine-name or hostname first); does not apply to desktop or thinkpad.
---

# ESET Endpoint Antivirus on `ubuntu-gocloud`

These are facts about the physical machine, not about this repo's Nix code. They don't apply to `desktop` or `thinkpad`. Check `.machine-name` (or `hostname`) before assuming any of this is relevant.

## ESET is installed and can interfere with almost anything that touches the filesystem or the network

`ubuntu-gocloud` runs **ESET Endpoint Antivirus** (`eea.service`) with real-time (on-access) protection, centrally managed via ESET PROTECT (`eraagent.service` / `ERAAgent`). Treat it as a standing suspect for *any* unexplained failure on this host, not just Nix builds — anything that involves writing a file that resembles malformed/fuzzing/exploit test data, or downloading over HTTPS, can be affected:

- **On-access file scanning**: it can silently quarantine a file the instant it's written to disk (even mid-build, inside a sandbox), turning what looks like a filesystem/permissions bug into `PermissionDenied` / `Operation not permitted` on a file that was just fine seconds before, or that vanishes between two commands.
- **Full TLS interception**: it MITMs HTTPS traffic on this machine to scan it in transit. `curl -v` against any HTTPS URL will show a certificate chain re-signed by `issuer: CN=ESET SSL Filter CA`, not the site's real CA. If ESET doesn't like what's streaming in, it resets the connection (`Recv failure: Connection reset by peer`) before the file ever reaches disk. This means a download can fail for antivirus reasons even before the on-access scanner gets a chance to act.

**Generic symptom pattern that should make you suspect ESET**, regardless of which tool or package triggers it:
- A `PermissionDenied`/`Operation not permitted` error on a freshly-created or freshly-downloaded file, especially one with no plausible reason to have restrictive permissions.
- A file that exists when you `ls`/`stat` it once, then is gone or unreadable moments later, with no `rm`/build step of your own that would explain it.
- An HTTPS download that resets mid-transfer for no networking-related reason.
- Any of the above happening on a file whose name/content looks like a security test fixture (fuzzing corpora, deliberately malformed images/archives/binaries, exploit PoCs, EICAR-like strings) — these are exactly what a heuristic AV engine is tuned to flag, and upstream projects often ship them unmodified in their source/test trees.

**Don't spend time re-diagnosing the build tool, the package manager, or disk/store corruption first** when you see this pattern — check ESET before anything else. It's much faster and it's usually the actual cause.

## How to interact with ESET from a Claude Code session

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

## Diagnostic workflow for a new ESET-suspected issue

1. Reproduce the failure with the most minimal command possible (isolate it from `home-manager`/`just deploy` if you can — e.g. build just the one failing derivation with `nix build`, or `curl -v` the one URL, so you have a clean, small repro before looping the user in).
2. Run `quar -l` (no sudo). If the path/filename from the error is listed, you're done diagnosing — move to the fix.
3. If `quar -l` doesn't show it, it might be a network-layer block instead of a file-quarantine: re-run the download with `curl -v` and check whether the TLS issuer is `ESET SSL Filter CA` and whether the connection resets.
4. If neither shows anything, ask the user to pull the sudo-gated logs (`lslog -d`, `-b`, `-u`) around the failure's timestamp before concluding it's *not* ESET — those logs see more than quarantine does.
5. Fix is (almost always) a **Detection exclusion by SHA-1 hash**, not a path-based Performance exclusion — Performance exclusions don't support wildcards in the middle of a path, so they can't match a file that lands in a different `/nix/store/<hash>-...` subpath every time a package's pinned source hash changes. Get the hash either from `quar -l`'s `Hash` column, or by fetching the file's known-good upstream content out-of-band (e.g. via the project's GitHub API, `repos/<owner>/<repo>/contents/<path>?ref=<tag>`, decoding the base64 `content` field and hashing it in memory) if the file itself won't survive being written to disk long enough to hash directly.
6. Because this host is managed via ESET PROTECT, a fix applied locally (`quar -e`, or the local ESET GUI) may not survive the next policy sync. If the user wants a durable fix, tell them the exclusion needs to be added at the ESET PROTECT policy level too, not just locally — that's on whoever administers ESET for this machine, not something fixable from the CLI alone.

**Known instance** (first one found, kept here as a worked example): `wuffs` (pulled in by `ghostty`) — ESET quarantines `test/data/artificial-jpeg/hippopotamus-bad-comment-length.jpeg` (a deliberately malformed JPEG in wuffs' own test corpus) as `Win32/Exploit.MS04-028`. Confirmed via `quar -l` on this machine and corroborated by an unrelated public report on the same file, [google/wuffs#164](https://github.com/google/wuffs/issues/164). This is a real, upstream-acknowledged false positive on a test fixture, not an actual threat.
