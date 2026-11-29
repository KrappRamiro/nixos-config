Implement the change described below in this repository. It is a NixOS
and Home Manager flake; read CLAUDE.md first. Change only what the
description asks for. When done, run `just check` if the Justfile has
that recipe, and fix what it reports. Do not commit.

Change description:

osd: debounce mic mute toggle

The Ideapad extra buttons device on ubuntu-gocloud sends XF86AudioMicMute
twice per key press, so the mic unmuted right after muting. A second run
within 400 ms is now ignored.

