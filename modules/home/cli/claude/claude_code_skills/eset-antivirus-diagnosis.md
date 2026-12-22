---
name: eset-antivirus-diagnosis
description: Use on the work laptop (ubuntu-gocloud) to diagnose ESET Endpoint Antivirus interference, in any directory or repo. Triggers - PermissionDenied or "Operation not permitted" on a file that was just written; files vanishing between two commands; a Nix build failing on a test fixture (malformed image, fuzzing corpus, exploit sample); HTTPS downloads resetting mid-transfer ("Connection reset by peer"); a TLS chain issued by "ESET SSL Filter CA"; an app whose local (127.0.0.1) websocket or HTTP connection is rejected, such as Steam's "Unexpected Transport Error (0x3008)"; the ESET GUI not opening; stopping ESET for a while. Lists the ESET CLI commands, which ones need root, and the fix (detection exclusion by hash).
---

# ESET Endpoint Antivirus on the work laptop

Facts about the physical Ubuntu work laptop (`ubuntu-gocloud`), not about
Nix code. They don't apply to `desktop` or `thinkpad`.

## ESET can interfere with anything that touches files or the network

The laptop runs **ESET Endpoint Antivirus** (`eea.service`) with real-time
(on-access) protection, managed centrally through ESET PROTECT
(`eraagent.service`, `ERAAgent`). Treat it as a suspect for any unexplained
failure here, not only Nix builds:

- **On-access scanning** can quarantine a file the instant it is written
  (even mid-build, inside a sandbox). That looks like a permissions bug:
  `PermissionDenied` or `Operation not permitted` on a file that was fine
  seconds before, or a file that vanishes between two commands.
- **TLS interception**: ESET re-signs HTTPS traffic to scan it. `curl -v`
  against any HTTPS URL shows `issuer: CN=ESET SSL Filter CA`. If ESET
  dislikes the stream it resets the connection (`Recv failure: Connection
  reset by peer`) before the file reaches disk.
- **Transparent proxy, loopback included**: web access protection (`wapd`,
  user `eset-eea-wapd`, uid 993, listening on `127.0.0.1:40977`) relays
  HTTP connections, even ones to `127.0.0.1`. An app that checks which
  process connected to its local port sees `wapd` and refuses. Without
  root: `ss -tne` shows the client side of the connection owned by
  `uid:993`.

Suspect ESET first, before the build tool, package manager or store
corruption, when you see:

- `PermissionDenied` or `Operation not permitted` on a freshly created or
  downloaded file.
- A file that exists on one `stat` and is gone or unreadable moments later,
  with no step of yours that removes it.
- An HTTPS download that resets mid-transfer with no network reason.
- Any of the above on a file that looks like a security test fixture:
  fuzzing corpora, deliberately malformed images, archives or binaries,
  exploit PoCs, EICAR-like strings. Upstream projects often ship these in
  their test trees, and heuristic engines are tuned to flag them.

## ESET CLI from a Claude Code session

Tools live in `/opt/eset/eea/bin/` and `/opt/eset/eea/sbin/`; each takes
`--help`. Some work as the regular user, most need root. Root on this
laptop is gated by Admin By Request: load the `admin-by-request` skill. In
short, don't run `sudo` yourself, don't loop on `sudo -n`, and ask the user
to run the command with `! <command>` (or to get it from IT), then read the
output from their message.

**No root needed (try these first):**

| Command | What it shows |
|---|---|
| `/opt/eset/eea/bin/quar -l` | Quarantine: id, time, original path, detection name and type (for example `Trojan`), size, SHA-1. Best first move: if the path from your error is here, the cause is confirmed. |
| `/opt/eset/eea/bin/odscan -l` | Running on-demand scans (usually empty) |
| `/opt/eset/eea/bin/odscan --list-profiles` | Scan profiles (`@In-depth scan`, `@Smart scan`, ...) |
| `/opt/eset/eea/sbin/lslog -s` | On-demand scan history |

**Needs root (ask the user):**

| Command | What it shows |
|---|---|
| `sudo /opt/eset/eea/sbin/lslog -d` | Detection log (the one that matters most after `quar -l`) |
| `sudo /opt/eset/eea/sbin/lslog -b` | Blocked files |
| `sudo /opt/eset/eea/sbin/lslog -u` | URL log (TLS interception and web filter) |
| `sudo /opt/eset/eea/sbin/lslog -t` | Network access protection |
| `sudo /opt/eset/eea/sbin/lslog -e` | General events (the default view, rarely useful) |
| `sudo /opt/eset/eea/sbin/lslog -l` | Device control |
| `sudo /opt/eset/eea/bin/lsdev -l` | Recognized devices |
| `sudo /opt/eset/eea/bin/upd -l` | Detection engine module versions |
| `sudo /opt/eset/eea/sbin/lic -s` | License status |

`lslog` takes `-f` (`--follow`) to tail and `-c` (`--csv`) for parseable
output. Without a type flag it shows the event log, not detections, so
pick the flag on purpose.

**Changes ESET's behavior: never run these, and suggest them only with the
user's explicit go-ahead:**

| Command | Effect |
|---|---|
| `sudo /opt/eset/eea/bin/quar -e <id>` | Restore a quarantined file and add a detection exclusion for its hash (the usual fix for a confirmed false positive) |
| `sudo /opt/eset/eea/bin/quar -r <id> [--restore-path=path]` | Restore only, no exclusion (it will likely be quarantined again) |
| `sudo /opt/eset/eea/bin/quar -d <id>` | Delete a quarantined file for good |
| `sudo /opt/eset/eea/bin/upd -r <hours>` | Roll back the detection engine and block updates for N hours |

## Stopping ESET for a while

Only with the user's go-ahead and IT's permission: it leaves the laptop
without real-time protection, and ESET PROTECT will likely report it.

- Prefer the narrow fix: an exclusion or turning off only the module that
  gets in the way (for example web access protection), in the GUI.
- Units: `eea.service` (the product, main PID `startd`) and
  `eraagent.service` (the ESET PROTECT agent). Leave `eraagent` alone.
- `sudo systemctl stop eea` takes 2 minutes and looks hung: the daemons
  ignore SIGTERM until `TimeoutStopUSec=2min`, then the unit ends `failed`
  with `Result=timeout`. Follow it with `systemctl status eea` instead of
  pressing Ctrl+C.
- `KillMode=process`: the timeout kills only `startd`, and a child can
  survive (`updated` did). List leftovers with
  `pgrep -a -f /opt/eset/eea/` and give the user `sudo kill -9 <pid>`.
- It comes back on the next boot (the unit is enabled). Start it earlier
  with `sudo systemctl start eea`.

## Workflow for a new suspected case

1. Reduce to the smallest repro: build only the failing derivation with
   `nix build`, or `curl -v` the one URL.
2. Run `quar -l`. If the path from the error is listed, diagnosis is done.
3. If not, it may be a network block: rerun the download with `curl -v` and
   check for `ESET SSL Filter CA` and a connection reset.
4. If neither shows anything, ask the user for `lslog -d`, `-b` and `-u`
   around the failure time before ruling ESET out; they see more than the
   quarantine does.
5. The fix is almost always a **detection exclusion by SHA-1**, not a path
   exclusion: path (performance) exclusions don't accept wildcards in the
   middle of a path, so they can't follow a file into a new
   `/nix/store/<hash>-...` path after a source update. Take the hash from
   `quar -l`, or, if the file never survives on disk long enough, fetch the
   upstream content another way (for example the GitHub API,
   `repos/<owner>/<repo>/contents/<path>?ref=<tag>`, decoding the base64
   `content` in memory) and hash that.
6. ESET PROTECT manages this laptop, so a local fix (`quar -e`, the local
   GUI) may not survive the next policy sync. A durable fix is an exclusion
   in the ESET PROTECT policy, which only the ESET administrator (IT) can
   add.

## Known cases

- `wuffs` (pulled in by `ghostty`): ESET quarantines
  `test/data/artificial-jpeg/hippopotamus-bad-comment-length.jpeg`, a
  deliberately malformed JPEG in wuffs' test corpus, as
  `Win32/Exploit.MS04-028`. Confirmed with `quar -l` here and matching an
  independent public report,
  [google/wuffs#164](https://github.com/google/wuffs/issues/164). A real
  false positive on a test fixture.
- Boot logs show `Cannot retrieve information about user "" (uid 60578)`
  and `sudo: root : unknown user #60578` while ESET restarts
  `eea-user-agent`, plus `Failed to resolve user 'eset-eea-wapd'` in udev.
  They came with the GDM black screen caused by ABR's NSS module (see the
  `admin-by-request` skill) and are probably a side effect of it (not
  verified). They do not block the boot.
- Steam (Flatpak) stops at "Unexpected Transport Error (0x3008)". ESET's
  web access protection (`wapd`, uid `eset-eea-wapd`) proxies loopback
  HTTP too, including the websocket from `steamwebhelper` to the Steam
  client on `127.0.0.1`. Steam checks which process opened the socket, finds
  `wapd` instead of its webhelper, and rejects it (`transport_client.txt`:
  `Checked: 0/<pid>`, `Connection rejected`). Proof without root:
  `ss -tne | grep <steam port>` shows the client side owned by `uid:993`
  (`getent passwd 993`). Fix: an exclusion in web access protection
  (`127.0.0.1` and `::1`, or the Steam apps), which only IT can add through
  ESET PROTECT.
- The ESET GUI did not open from rofi under sway: D-Bus activation runs
  `egui_autorestart.sh`, which exits 1 unless a GNOME, Xfce, KDE, MATE or
  Cinnamon session manager runs, and a fresh `egui` ignores the first
  Activate. `hosts/ubuntu-gocloud/home.nix` overrides the `eset.eea` D-Bus
  service (starts `egui` directly) and desktop entry (activates twice).
