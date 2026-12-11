Implement the change described below in this repository. It is a NixOS
and Home Manager flake; read CLAUDE.md first. Change only what the
description asks for. When done, run `just check` if the Justfile has
that recipe, and fix what it reports. Do not commit.

Change description:

thinkpad: blacklist acpi_tad so suspend-then-hibernate wakes on its timer

acpi_tad registered the firmware alarm clock as rtc0, which the kernel
wake alarm uses. That alarm cannot wake the machine from s2idle, so the
laptop stayed suspended until the lid opened. rtc_cmos is now rtc0 and
wakes it after HibernateDelaySec (tested with a 3 minute delay).

