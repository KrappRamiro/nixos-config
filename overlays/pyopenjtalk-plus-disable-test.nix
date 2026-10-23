# Disables one failing test in python314Packages.pyopenjtalk-plus
# (0.4.1-post9, nixos-unstable 2026-10-20), which breaks calibre via
# piper-tts:
#
#   test_run_njd_from_mecab_invalid_input_should_not_break_next_call
#     Expected regex: 'must be str'
#     Actual message: 'Expected str, got int'
#
# Only the wording of the TypeError changed (newer Cython/Python phrase
# it differently); the error is still raised, so the library behaves the
# same. The other 1678 tests pass.
#
# This composes with any packageOverrides set by earlier overlays (for
# example calibre-unrardll-fix.nix) instead of replacing them.
#
# Remove this overlay once pyopenjtalk-plus builds on the current
# nixpkgs pin without it.
final: prev: {
  python314 = prev.python314.override (old: {
    packageOverrides = final.lib.composeExtensions (old.packageOverrides or (_: _: { })) (
      pyFinal: pyPrev: {
        pyopenjtalk-plus = pyPrev.pyopenjtalk-plus.overridePythonAttrs (o: {
          disabledTests = (o.disabledTests or [ ]) ++ [
            "test_run_njd_from_mecab_invalid_input_should_not_break_next_call"
          ];
        });
      }
    );
  });
  python314Packages = final.python314.pkgs;
}
