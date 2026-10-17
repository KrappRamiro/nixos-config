# Disables ltrace's test suite (doCheck) to work around a build failure
# on nixpkgs-unstable as of 2026-10 (nixos-unstable rev c59305ba...,
# ltrace 0.7.91): 15 unexpected failures in the ltrace.minor/
# ltrace.torture suites, which exercise ptrace and are known to be
# sensitive to the build sandbox's kernel/ptrace_scope.
#
# This only skips the test suite; the ltrace binary itself is
# unaffected, and ltrace is only used here as a CLI tool (see
# modules/home/cli/monitoring.nix), not as a library.
#
# Remove this overlay once ltrace builds with doCheck left at its
# default on whatever nixpkgs pin is current.
final: prev: {
  ltrace = prev.ltrace.overrideAttrs (old: {
    doCheck = false;
  });
}
