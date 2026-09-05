# Disables avrdude's docs build (BUILD_DOC, texliveMedium + texinfo +
# texi2html) to work around a broken transitive dependency on
# nixpkgs-unstable: texliveMedium pulls in asymptote, which pulls in a
# python3.14 environment containing pyqt5. pyqt5's sip bindings target
# ABI v12, but the version vendored on this nixpkgs pin doesn't support
# it, so python3.14-pyqt5-5.15.10 fails to build with:
#   "_in_process.py: ABI v12 is being targeted but the PyQt5.QtCore
#   module doesn't support it"
#
# This only breaks avrdude's man pages/docs, not the avrdude CLI itself
# (qmk-via.nix only needs the binary). package.nix already exposes a
# `docSupport` argument for exactly this kind of opt-out (see
# pkgs/by-name/av/avrdude/package.nix).
#
# Remove this overlay once nixpkgs's pyqt5 is fixed for python3.14
# (check: does `pkgs.avrdude` build with docSupport left at its
# default?).
final: prev: {
  avrdude = prev.avrdude.override { docSupport = false; };
}
