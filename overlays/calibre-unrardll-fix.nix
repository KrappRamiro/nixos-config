# Fixes calibre's `unrarSupport = true` build, which currently fails with
# "fatal error: unrar/dll.hpp: No such file or directory" (confirmed still
# broken on nixpkgs master, not just this pin).
#
# Root cause: nixpkgs has two unrelated packages both named "unrar":
#   - pkgs.unrar                    the C library/CLI (rarlab.com), which
#                                    ships unrar/dll.hpp in its "dev" output
#   - python3Packages.unrar         Python bindings for that C library
#                                   (pkgs/development/python-modules/unrar)
#
# python3Packages.unrardll's `{ unrar }` argument is meant to resolve to the
# C library, but calibre.nix pulls unrardll in via `with ps; [ ... unrardll ]`
# inside `python.withPackages`, where `ps` is the python package set itself —
# so `unrardll` there is `ps.unrardll`, callPackage'd in the python package
# set's scope, where the closest binding for its `unrar` argument is the
# *other* python3Packages.unrar (the bindings package), not the C library.
# unrardll ends up built without the C library's headers on its include path
# and fails to compile its C extension.
#
# The fix has to go through `python314.override { packageOverrides = ...; }`
# rather than a plain `python314Packages.overrideScope`, because
# `python.withPackages`'s `ps` argument is bound to the python interpreter's
# own `passthru.pkgs` fixpoint (baked in when the interpreter derivation was
# built), which an outer overrideScope on `python314Packages` alone does not
# reach.
#
# Already reported and fixed upstream:
#   https://github.com/NixOS/nixpkgs/issues/559101
#   https://github.com/NixOS/nixpkgs/pull/558309
#     ("python3Packages.{rarfile,unrardll}: fix build", adds
#     `inherit (pkgs) unrar;` to the unrardll callPackage call in
#     pkgs/top-level/python-packages.nix — the same fix this overlay
#     applies, just upstream instead of locally.)
#
# Remove this overlay once PR 558309 merges and reaches nixos-unstable
# (check: does `nix flake check` still need it, or does a plain
# `pkgs.calibre.override { unrarSupport = true; }` build without it).
final: prev: {
  python314 = prev.python314.override {
    packageOverrides = pyFinal: pyPrev: {
      unrardll = pyPrev.unrardll.override { unrar = final.unrar; };
    };
  };
  python314Packages = final.python314.pkgs;
}
