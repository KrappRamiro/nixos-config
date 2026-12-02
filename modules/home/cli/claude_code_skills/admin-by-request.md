---
name: admin-by-request
description: Use on the work laptop (ubuntu-gocloud) before anything that touches Admin By Request (ABR) or needs root. Triggers - sudo prints "not enabled by Admin By Request" or "Admin sessions for sudo commands are not allowed"; sudo aborts or dumps core; the ABR tray button "Request administrator access" does nothing; a task needs root (apt, dpkg, systemctl on system units, files in /etc); installing, reinstalling, upgrading, stopping or restarting any abr-* package or service; editing /etc/nsswitch.conf or /etc/pam.d; the laptop boots to a black screen after the disk password, or GDM says "maximum number of display failures reached"; setting up ABR on a new work machine. Explains how ABR hooks sudo, PAM, NSS and polkit, the two incidents it caused (sudo crash, GDM black screen), their fixes and how to avoid them.
---

# Admin By Request (ABR) on the work laptop

Facts about the physical Ubuntu work laptop (`ubuntu-gocloud`, hostname
from running `hostname`), not about Nix code. They don't apply to `desktop` or
`thinkpad`. ABR is a company security control: Claude never disables,
uninstalls or bypasses it. Everything below was verified on the machine
unless it says otherwise. Dates are 2026.

## What ABR installs and hooks

Packages (Debian packages, suffix `-Abr.Ubuntu2604`, versions as of
2026-12): `abr-linux` 4.1.2 (meta), `abr-service` 4.1.6, `abr-gui` 4.1.8,
`abr-cli` 2.1.6, `abr-interfaces` 4.1.5 and four plugins. Dependencies
include `sssd-dbus`, `libdbus-cxx2`, `python3-regex`.

| Plugin | Hooks into | Effect |
|---|---|---|
| `abr-sudo-plugin` 3.1.6 | sudo (policy/group plugin, RPC socket to `abr-service`, policies in `/etc/abr/policies.d`) | Decides every `sudo`. Without the service, sudo crashes. |
| `abr-pam-plugin` 2.1.6 | `/etc/pam.d/common-{auth,account,password,session,session-noninteractive}`, `su` (`pam_abr.so`, first auth line with `perm_denied=die`) | Runs in every login, sudo, su. |
| `abr-nss-plugin` 1.1.6 | `/etc/nsswitch.conf` lines `passwd`, `group`, `initgroups` (`libnss_abr`) | Loaded inside every process that resolves a user, including GDM and setuid helpers. Caused the black screen. |
| `abr-polkit-plugin` 3.1.6 | polkit | pkexec and GUI auth prompts go through ABR. |

Other parts: `abr-service.service` (root daemon, `/usr/bin/abr-service`);
`abr-gui` (user tray app); `/usr/bin/abr` CLI (`start`, `finish`, `status`,
`settings`, `version`); logs in `/var/log/abr/` (root only, including the
per-user folder); config in `/etc/abr/`.

The packages' maintainer scripts rewrite PAM and nsswitch on every install,
reinstall or upgrade. Before 2026-12-01 the laptop had ABR from the vendor
installer without the NSS and PAM plugins; `apt -y reinstall abr-linux
abr-gui` on 2026-12-01 installed all nine `abr-*` debs for the first time
(dpkg shows `install <none> -> ...`), plugins included, and that is what
broke the boot.

## Hard rules for Claude

- Never stop, restart, mask or disable `abr-service`, and never kill it.
  Stopping it broke sudo completely (incident 1).
- Never uninstall ABR, remove `pam_abr.so` from PAM, or remove `abr` from
  nsswitch. The only verified, IT-approved change is the nsswitch order
  (incident 2).
- Never set `AllowSudo` or other keys in a local `/etc/abr/policies.d`
  file to get around the portal policy.
- After any apt or dpkg run that touches `abr-*`, check the nsswitch order
  (incident 2) before the next reboot.
- The access request form is the user's: Claude may open the dialog but
  never submits it.
- When a root task is blocked by ABR, say so and stop. Don't loop on
  `sudo`, `sudo -n` or `pkexec`. Prefer Nix (`nix run`, Home Manager) for
  tools: it needs no root.
- Changes to `/etc` on this laptop need IT approval. Record what changed
  and how to revert it.

## Getting root

1. `abr status` (no sudo): `Operational status Ok` and `Cloud connectivity
   Online` mean the client is healthy.
2. The CLI cannot start a session (`abr start` answers `Please use the ABR
   for Linux GUI instead`). On sway the tray click does nothing: waybar
   sends the dbusmenu method `EventGroup`, which `abr-gui` doesn't
   implement (`dbus-cxx: unable to find method named EventGroup`). Send a
   plain `Event` by hand (item 1 is "Request administrator access", item 2
   "About"):

   ```
   busctl --user call org.kde.StatusNotifierItem.Abr /com/adminbyrequest/DBusMenu com.canonical.dbusmenu Event isvu 1 clicked s "" 0
   ```

   A window titled "Admin By Request" (`app_id` `abr-gui`) opens. If the
   call times out, `abr-gui` is hung: `pkill -x abr-gui`, start
   `/usr/bin/abr-gui` again with `LD_LIBRARY_PATH` and `LD_PRELOAD` unset
   (Nix libraries in a Claude Code shell break it), then retry.
3. After approval the dialog shows "Administrator access" with a countdown.
   Close it with Finish or `abr finish`.

### Admin session active but sudo still blocked

`Admin sessions for sudo commands are not allowed by Admin By Request`
means the portal policy forbids sudo during admin sessions (the vendor
default). `abr settings --reload` prints the policy received:
`AllowSudo`, `AllowSudoForEveryone`, `AllowSudoInteractive` were all
`false`, and `ComputerGroups = []`. Portal path: Endpoint Privilege
Management > Settings > Linux Settings > Lockdown > Sudo ("Allow sudo
terminal commands", "Allow sudo for non-sudoers", "Allow sudo interactive
sessions"; the mapping to client keys is a guess by name). "Lockdown" is
only the portal section name. Clients sync about every four hours; "About
Admin By Request" in the tray forces a sync. Only IT can change it. Docs:
https://docs.adminbyrequest.com/portal/settings/linux.htm and
https://docs.adminbyrequest.com/endpoints/linux/portal-admin.htm

So in practice there is no root on this laptop from a terminal. Root work
done so far went through IT, or from an Ubuntu live USB (unlock LUKS,
`chroot` into the installed system) with IT's approval.

## Incident 1 (2026-12-01): stopping abr-service breaks sudo

While looking for a way to install a tool, a session stopped
`abr-service`. After that every `sudo` aborted with an exception from the
ABR sudo plugin and a core dump (exit code 134) instead of asking for a
password: the plugin stays loaded in sudo and cannot reach the service
socket. Starting the service again needs root, which is now broken, so
`sudo systemctl start abr-service` cannot work either.

Recovery: reboot (the unit stays enabled, so it starts at boot; expected,
not tested on its own), or a root shell from a live USB chroot or from IT.
Lesson: ABR's sudo path depends on the daemon. Treat the daemon as part of
sudo.

## Incident 2 (2026-12-01/02): black screen at boot (GDM gives up)

### Symptom

After the LUKS password: black screen with a blinking white line, TTYs dead.
Same with `nomodeset`. `systemd.unit=multi-user.target` reaches a text
login (no GDM). It looks like a kernel or GPU hang but is not: the journal
shows systemd reaching GDM and a clean power-off when the button is pressed.

Journal of a failed boot:

```
gdm-launch-environment: session opened for user gdm-greeter(uid=60579)
systemd[1]: Created slice user-60578.slice - User Slice of UID 60578.
gdm-wayland-session: ... XDG_RUNTIME_DIR "/run/user/60578" is owned by uid 60578, not our uid 60579
gnome-session: Failed to start unit gnome-session@ubuntu.target: ... Name "org.freedesktop.systemd1" does not exist
gdm3: GdmDisplay: Session never registered, failing
gdm3: GdmLocalDisplayFactory: maximum number of display failures reached. Giving up.
```

The GDM greeter users (`gdm-greeter`, `gdm-greeter-2`, uids 60578 and up)
are dynamic users served by `nss-systemd`. The greeter ran with one uid
while logind built `user@` and `/run/user/<uid>` for another (off by one),
so its session never registered. It was a race: one boot half worked.

### Cause (verified)

The `postinst` of `abr-nss-plugin` puts `abr` before `systemd`:

```
passwd:         files abr systemd sss
group:          files abr systemd sss
initgroups:     files abr systemd sss
```

With `abr` consulted before `nss-systemd`, the greeter's uid comes out
inconsistent. How `libnss_abr` does that internally is not verified.

Controlled tests (one variable each, journal checked for each boot):

| Test | Result |
|---|---|
| Production order (`files abr systemd sss`) | fails, 4 of 4 |
| `abr` removed from nsswitch | works, 2 of 2 |
| `pam_abr.so` removed from PAM only | fails, 1 of 1 |
| both removed | works, 1 of 1 |
| `abr` moved after `systemd` | works, 2 of 2 |

So the NSS order alone is the cause; PAM is not needed for the failure.
Kernel, amdgpu, initramfs, plymouth and disk space were ruled out.

### Fix applied (2026-12-02, approved by IT)

1. `/etc/nsswitch.conf`: `passwd`, `group`, `initgroups` =
   `files systemd abr sss`. ABR stays in all three lines and stays active.
2. Persistence: the `postinst` respects `passwd`/`group` that already
   contain `abr`, but always rewrites `initgroups` as `files abr systemd
   sss`, and ABR has no setting to stop it. So a dpkg hook restores the
   order after every dpkg run (apt, unattended-upgrades, `dpkg -i`). It
   only writes when something is wrong, backs up to
   `/var/backups/nsswitch.conf.before-abr-nss-order.<date>`, logs with tag
   `abr-nss-order` (`journalctl -t abr-nss-order`), and always exits 0.
   Source in this repo: `hosts/ubuntu-gocloud/abr/`. Install with
   `just abr-nss-order` (needs root; see "Getting root").

Limits: it doesn't cover an installer that bypasses dpkg (the vendor
`abr-installer`). No ABR binary references `nsswitch`; only the `postinst`
writes it.

Revert: `sudo rm /etc/dpkg/dpkg.cfg.d/zz-abr-nss-order
/usr/local/sbin/abr-nss-order`, then put back the original order.

### Check it on any ABR machine

```
grep -E '^(passwd|group|initgroups):' /etc/nsswitch.conf   # abr must come after systemd
test -x /usr/local/sbin/abr-nss-order && cat /etc/dpkg/dpkg.cfg.d/zz-abr-nss-order
journalctl -b | grep -E 'is owned by uid|maximum number of display failures|Running GNOME Shell'
```

On a new work machine with ABR: check the order before the first reboot
after installing ABR debs, and ask IT to install the hook.

If the laptop is already stuck on the black screen: boot an Ubuntu live
USB, unlock LUKS, mount the root LV, read the journal with `journalctl -D
/mnt/root/var/log/journal --list-boots` and `-b <n>`, fix the order in
`/mnt/root/etc/nsswitch.conf`. A text login through
`systemd.unit=multi-user.target` also works, but sudo there is still
gated by ABR.

### Method that found it (reuse it)

To test a config change at boot without touching the disk: add GRUB
entries with `init=/path/test-init.sh mode=<x>`. The script runs as PID 1,
`mount --bind`s an alternative copy of the file (RAM only) according to the
mode read from `/proc/cmdline`, then `exec /usr/lib/systemd/systemd "$@"`.
One variable per entry, two runs each because of races, result read from
the journal. GRUB on that laptop: the EFI stub `configfile`s the real
menu, so Esc in the menu drops to `grub>`; the investigation set
`GRUB_TIMEOUT=-1` and wrapped the stub in a loop. If
`/etc/grub.d/42_investigation` still exists, those test entries are
leftovers to remove (with IT's OK) by restoring the original
`/etc/default/grub` and EFI stub and running `update-grub`.

### Secondary noise (still present on good boots, not blocking)

- AppArmor denies `unix-chkpwd` reading `/etc/abr/nss-plugin.conf`
  (`libnss_abr` is loaded inside the confined helper). Possible fix for IT:
  `/etc/apparmor.d/local/unix-chkpwd` with `/etc/abr/nss-plugin.conf r,`.
  Not applied.
- sssd sockets "Dependency failed" and `org.freedesktop.sssd.infopipe`
  times out after 25 s (ABR depends on `sssd-dbus`). Not touched.
- ESET logs `unknown user #60578` while restarting `eea-user-agent`:
  probably a side effect of the same uid mismatch (not verified). See the
  `eset-antivirus-diagnosis` skill for ESET itself.

### Asked of IT and the ABR vendor

- Written record of the approval for the nsswitch change and the hook.
- Vendor: make the `abr-nss-plugin` installer put `abr` after `systemd`
  (also in `initgroups`) or keep the existing order; confirm whether
  `libnss_abr` should answer for systemd dynamic users; ship the AppArmor
  rule for `unix-chkpwd`.
