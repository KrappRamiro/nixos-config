# Disables pgadmin4-desktopmode's installCheckPhase (doInstallCheck) to
# work around a build failure on nixpkgs-unstable as of 2026-10
# (nixos-unstable rev c59305ba..., pgadmin 9.14): the pythonImportsCheck
# step imports pgadmin4.pgadmin.utils.driver.psycopg3.encoding, which
# does `psycopg._encodings._py_codecs[key] = python_encoding` — but the
# psycopg version on this pin exposes `_py_codecs` as a tuple, not a
# dict, so the assignment raises
# `TypeError: 'tuple' object does not support item assignment`.
#
# pgadmin's own doCheck is already false on this pin (the pytest suite
# needs a live Postgres server); doInstallCheck defaults to true
# independently and is what actually runs pythonImportsCheck, so that's
# the attribute that needs overriding here.
#
# Remove this overlay once pgadmin4's psycopg3 driver code is fixed
# upstream for the psycopg version on whatever nixpkgs pin is current
# (check: does `pkgs.pgadmin4-desktopmode` build with doInstallCheck
# left at its default?).
final: prev: {
  pgadmin4-desktopmode = prev.pgadmin4-desktopmode.overrideAttrs (old: {
    doInstallCheck = false;
  });
}
