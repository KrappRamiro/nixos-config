# Restores the Python `speechd` module in speechd-minimal, which calibre
# needs for text-to-speech. Without it, calibre's
# test_speech_dispatcher fails with "No module named 'speechd'" and the
# whole calibre build fails (nixos-unstable 2026-10-20, calibre 9.16.0,
# speechd 0.12.1; Hydra has no cached calibre for this pin either).
#
# Root cause: speechd builds with strictDeps, but its python interpreter
# is only in buildInputs, so ./configure can't run it and silently skips
# the Python bindings. Putting python in nativeBuildInputs too fixes it.
#
# Scoped to calibre only: overriding speechd-minimal globally would
# change qtspeech and chromium too and force them to build from source.
#
# Remove this overlay once calibre builds on the current nixpkgs pin
# without it.
final: prev: {
  calibre = prev.calibre.override {
    speechd-minimal = prev.speechd-minimal.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.python314 ];
    });
  };
}
